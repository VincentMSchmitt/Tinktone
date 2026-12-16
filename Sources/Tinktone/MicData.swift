import Foundation

/// The data the Tinktone firmware sends over the line-out, above the voice (ADR 8). The format
/// is `firmware/protocol.py`; docs/mic-data-protocol.md describes it.
enum MicData {
  static let rate = 48000
  static let samplesPerBit = 96  // 500 bits/s
  static let spaceHz = 15000.0  // bit 0
  static let markHz = 16000.0  // bit 1
  static let pilotHz = 18000.0
  static let leadBits = 4
  static let sync: [UInt8] = [0, 0, 1, 0, 1, 1, 0, 1, 1, 1, 0, 1, 0, 1, 0, 0]
  static let messageBytes = 6
  /// Each byte of the message and its CRC-16 is sent as two Hamming(7,4) code words.
  static let codeWords = 2 * (messageBytes + 2)
  static let payloadBits = 7 * codeWords

  /// CRC-16/CCITT-FALSE.
  static func crc16(_ data: [UInt8]) -> UInt16 {
    var crc: UInt16 = 0xFFFF
    for byte in data {
      crc ^= UInt16(byte) << 8
      for _ in 0..<8 { crc = crc & 0x8000 != 0 ? (crc << 1) ^ 0x1021 : crc << 1 }
    }
    return crc
  }

  /// The four data bits of a code word sent as p1 p2 d1 p3 d2 d3 d4, and whether a wrong bit
  /// was repaired.
  static func hammingDecode(_ word: [UInt8]) -> (nibble: UInt8, repaired: Bool) {
    var b = word
    let syndrome =
      Int(b[0] ^ b[2] ^ b[4] ^ b[6]) | Int(b[1] ^ b[2] ^ b[5] ^ b[6]) << 1
      | Int(b[3] ^ b[4] ^ b[5] ^ b[6]) << 2
    if syndrome != 0 { b[syndrome - 1] ^= 1 }
    return (b[2] << 3 | b[4] << 2 | b[5] << 1 | b[6], syndrome != 0)
  }

  /// The message in the `payloadBits` after the sync word, how many bits were repaired, and
  /// whether its CRC holds. Payload bit `j × codeWords + i` is bit `j` of code word `i`.
  static func decodePayload(_ bits: [UInt8]) -> (message: [UInt8], repaired: Int, intact: Bool) {
    var nibbles = [UInt8]()
    var repaired = 0
    for i in 0..<codeWords {
      let (nibble, fixed) = hammingDecode((0..<7).map { bits[$0 * codeWords + i] })
      nibbles.append(nibble)
      if fixed { repaired += 1 }
    }
    let data = stride(from: 0, to: codeWords, by: 2).map { nibbles[$0] << 4 | nibbles[$0 + 1] }
    let message = Array(data.prefix(messageBytes))
    let check = UInt16(data[messageBytes]) << 8 | UInt16(data[messageBytes + 1])
    return (message, repaired, crc16(message) == check)
  }
}

/// One message from the Tinktone firmware: what happened, and the mic's whole state then.
struct MicMessage: Equatable {
  enum Kind: UInt8 {
    case state = 0, press, release
  }
  enum Control: UInt8 {
    case mode = 0, slot, execute
  }
  let kind: Kind
  /// Counts events from 0 to 15, so a repeated event can be told apart from a new one.
  let number: Int
  /// The control pressed or released; nil for a state message.
  let control: Control?
  /// 0 for mode off, then 1–4.
  let mode: Int
  /// 1–4.
  let slot: Int
  let down: Set<Control>
  let held: Bool
  /// How far the handle is squeezed: 0 released to 255 fully squeezed.
  let position: Int
  /// 0 turned fully down to 255 fully up.
  let knob: Int

  /// Nil when `bytes` isn't a message this version understands.
  init?(_ bytes: [UInt8]) {
    guard bytes.count == MicData.messageBytes, let kind = Kind(rawValue: bytes[0] >> 4) else {
      return nil
    }
    self.kind = kind
    number = Int(bytes[0] & 0x0F)
    if kind == .state {
      control = nil
    } else {
      guard let control = Control(rawValue: bytes[1]) else { return nil }
      self.control = control
    }
    mode = Int(bytes[2] & 0x07)
    guard mode <= 4 else { return nil }
    slot = Int(bytes[2] >> 3 & 0x03) + 1
    down = Set(
      [Control.mode, .slot, .execute].enumerated().compactMap {
        bytes[3] & 1 << $0.offset != 0 ? $0.element : nil
      })
    held = bytes[3] & 0x08 != 0
    position = Int(bytes[4])
    knob = Int(bytes[5])
  }
}

/// Finds the firmware's frames in the 48 kHz input and decodes them, and hears the pilot.
/// Ported from the receiver of the robust-link spike, which lost 2 of 1,197 frames on the mic.
struct MicDataReceiver {
  private static let n = MicData.samplesPerBit
  /// The block over which the noise in the band and the pilot are measured: 20 ms.
  private static let block = 960
  private static let noiseHz = [13000.0, 14000.0]
  /// The weakest data counted, as a sine's amplitude, and how far above the noise it must be.
  private static let minAmplitude = 30.0
  private static let margin = 3.0
  /// The pilot must be this many times stronger than the noise in the band, and at least this
  /// share of its usual strength, so a short blip doesn't count while loud speech, which raises
  /// the noise, doesn't drown it.
  private static let pilotMargin = 3.0
  private static let pilotFloor = 1.0 / 3
  /// How fast the usual strength follows the pilot, per 20 ms: about a second to settle.
  private static let pilotLearning = 0.05
  /// How far the sync word may move the timing found from the lead-in, in samples.
  private static let slack = 24
  private static let afterLead = MicData.sync.count + MicData.payloadBits
  private static let syncSigns = MicData.sync.map { $0 == 1 ? 1.0 : -1.0 }

  /// Whether the pilot was in the latest 20 ms: the handle is held.
  private(set) var pilot = false
  /// The pilot's amplitude and the noise in the band in the latest 20 ms, for the diagnostic log.
  private(set) var pilotLevel = 0.0
  private(set) var noiseLevel = 0.0
  /// The pilot's usual strength, learned from every block where it clears the noise, so it
  /// follows the input volume down as well as up. 0 until the pilot is first heard.
  private(set) var usualPilot = 0.0
  /// Frames whose CRC held, and frames found but beyond repair.
  private(set) var intactFrames = 0
  private(set) var damagedFrames = 0

  private enum Phase { case idle, lead, frame }
  private var phase = Phase.idle
  private var history = [Double](repeating: 0, count: n)
  private var at = 0
  private var count = 0
  private let rotation: [(re: Double, im: Double)]
  private var bins = [(re: 0.0, im: 0.0), (re: 0.0, im: 0.0)]  // space, mark
  private var threshold = minAmplitude * margin * Double(n) / 2
  private var run = 0
  private var start = 0
  /// Mark minus space for each window while a frame comes in; index i is the window that ends
  /// at sample `start - slack + i`.
  private var diff = [Double]()
  /// The same for the latest samples, so the start of a frame, which lies before the moment it
  /// is recognised, is still at hand.
  private var recent = [Double](repeating: 0, count: n / 2 + slack + 1)
  private var recentAt = 0
  private var blockSamples = [Double]()
  private var lastEvent: (MicMessage.Kind, Int, MicMessage.Control?)?

  init() {
    rotation = [MicData.spaceHz, MicData.markHz].map {
      let k = Double(Int($0) * Self.n / MicData.rate)
      let angle = 2 * Double.pi * k / Double(Self.n)
      return (cos(angle), sin(angle))
    }
    blockSamples.reserveCapacity(Self.block)
  }

  /// The new messages in `samples`. A repeated copy of an event is left out; state messages
  /// always count.
  mutating func process(_ samples: [Int16]) -> [MicMessage] {
    var messages = [MicMessage]()
    for sample in samples {
      let x = Double(sample)
      if let message = step(x) { messages.append(message) }
      blockSamples.append(x)
      if blockSamples.count == Self.block {
        measure(blockSamples)
        blockSamples.removeAll(keepingCapacity: true)
      }
    }
    return messages.filter { message in
      guard message.kind != .state else { return true }
      let event = (message.kind, message.number, message.control)
      if let last = lastEvent, last == event { return false }
      lastEvent = event
      return true
    }
  }

  private mutating func step(_ x: Double) -> MicMessage? {
    let old = history[at]
    history[at] = x
    at = (at + 1) % Self.n
    for i in 0..<2 {
      let re = bins[i].re + x - old
      let im = bins[i].im
      bins[i] = (re * rotation[i].re - im * rotation[i].im, re * rotation[i].im + im * rotation[i].re)
    }
    let space = (bins[0].re * bins[0].re + bins[0].im * bins[0].im).squareRoot()
    let mark = (bins[1].re * bins[1].re + bins[1].im * bins[1].im).squareRoot()
    recent[recentAt] = mark - space
    recentAt = (recentAt + 1) % recent.count
    let sampleIndex = count
    count += 1
    switch phase {
    case .idle:
      run = mark > threshold && mark > 2 * space ? run + 1 : 0
      if run >= Self.n {
        phase = .lead
        run = 0
      }
    case .lead:
      run += 1
      if space > threshold && space > mark {
        // Half of the first sync bit, a 0, is in the window: it started n/2 samples ago.
        start = sampleIndex - Self.n / 2
        diff = (0..<recent.count).map { recent[(recentAt + $0) % recent.count] }
        phase = .frame
      } else if mark < threshold || run > Self.n * (MicData.leadBits + 4) {
        phase = .idle
        run = 0
      }
    case .frame:
      diff.append(mark - space)
      if sampleIndex >= start + Self.afterLead * Self.n + Self.slack {
        phase = .idle
        run = 0
        return finish()
      }
    }
    return nil
  }

  /// Mark minus space for the window that covers `bit` fully, with the timing moved by `offset`.
  private func value(_ offset: Int, _ bit: Int) -> Double {
    let i = Self.slack + offset + Self.n * (bit + 1) - 1
    return diff.indices.contains(i) ? diff[i] : 0
  }

  private mutating func finish() -> MicMessage? {
    // Fine timing: the offset at which the sync word reads most clearly.
    let offset = (-Self.slack...Self.slack).max { a, b in
      correlation(a) < correlation(b)
    }!
    let sync = MicData.sync.indices.map { value(offset, $0) > 0 ? UInt8(1) : 0 }
    guard zip(sync, MicData.sync).filter({ $0 != $1 }).count <= 2 else { return nil }
    let bits = (0..<MicData.payloadBits).map {
      value(offset, MicData.sync.count + $0) > 0 ? UInt8(1) : 0
    }
    let (bytes, _, intact) = MicData.decodePayload(bits)
    guard intact else {
      damagedFrames += 1
      return nil
    }
    intactFrames += 1
    return MicMessage(bytes)
  }

  private func correlation(_ offset: Int) -> Double {
    Self.syncSigns.enumerated().reduce(0) { $0 + $1.element * value(offset, $1.offset) }
  }

  private mutating func measure(_ block: [Double]) {
    let noise = Self.noiseHz.map { Self.amplitude(block, $0) }.max()!
    noiseLevel = noise
    pilotLevel = Self.amplitude(block, MicData.pilotHz)
    let clearsNoise = pilotLevel > max(noise, Self.minAmplitude) * Self.pilotMargin
    if clearsNoise {
      usualPilot = usualPilot == 0 ? pilotLevel : usualPilot + (pilotLevel - usualPilot) * Self.pilotLearning
    }
    pilot = clearsNoise && pilotLevel >= usualPilot * Self.pilotFloor
    let windowNoise = (Double(Self.block) / Double(Self.n)).squareRoot()
    threshold = max(noise * windowNoise, Self.minAmplitude) * Self.margin * Double(Self.n) / 2
  }

  /// The amplitude of the sine at `frequency` in `block` (Goertzel).
  static func amplitude(_ block: [Double], _ frequency: Double) -> Double {
    let c = 2 * cos(2 * Double.pi * frequency / Double(MicData.rate))
    var a = 0.0
    var b = 0.0
    for x in block {
      let next = x + c * a - b
      b = a
      a = next
    }
    return 2 * max(a * a + b * b - c * a * b, 0).squareRoot() / Double(block.count)
  }
}
