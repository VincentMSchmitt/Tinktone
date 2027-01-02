import Foundation

/// The data the Tinktone firmware sends over the line-out, above the voice (ADR 8, ADR 10). The
/// format is `firmware/protocol.py`; docs/mic-data-protocol.md describes it.
enum MicData {
  static let rate = 48000
  /// A frame is sent in steps of 2 ms, each at one of 16 pitches, a whole number of cycles each.
  static let samplesPerStep = 96
  static let pitches = Array(stride(from: 9000.0, through: 16500, by: 500))
  static let bitsPerStep = 4
  static let syncSteps = [0, 9, 3, 14, 6, 11, 1, 12]
  /// While the handle is held the pilot plays at one of these, from just held to fully squeezed.
  static let pilotPitches = Array(stride(from: 18000.0, through: 19500, by: 50))
  static let messageBytes = 6
  /// Each byte of the message and its CRC-16 is sent as two Hamming(7,4) code words.
  static let codeWords = 2 * (messageBytes + 2)
  static let payloadBits = 7 * codeWords
  static let payloadSteps = payloadBits / bitsPerStep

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

  /// The message in the `payloadBits` after the sync steps, how many bits were repaired, and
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

  /// The message in the `payloadSteps` pitch indexes after the sync steps. Each step carries 4
  /// bits, Gray-coded so a neighbouring pitch costs one bit.
  static func decodeSteps(_ steps: [Int]) -> (message: [UInt8], repaired: Int, intact: Bool) {
    var bits = [UInt8]()
    for step in steps {
      let value = step ^ step >> 1 ^ step >> 2 ^ step >> 3
      for shift in stride(from: bitsPerStep - 1, through: 0, by: -1) {
        bits.append(UInt8(value >> shift & 1))
      }
    }
    return decodePayload(bits)
  }
}

/// One message from the Tinktone firmware: what happened, and the mic's whole state then.
struct MicMessage: Equatable {
  enum Kind: UInt8 {
    case state = 0, press, release
    /// The mic is about to switch itself off, or has switched on.
    case sleep, wake
  }
  enum Control: UInt8 {
    case mode = 0, slot, execute
  }
  let kind: Kind
  /// Counts events from 0 to 15, so a repeated event can be told apart from a new one.
  let number: Int
  /// The control pressed or released; nil for any other message.
  let control: Control?
  /// Which protocol version the mic speaks, when it says it goes to sleep or woke up.
  let protocolVersion: Int?
  /// 1–4, or 0 from firmware before 0.3.1, with no mode LED lit.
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
    switch kind {
    case .state:
      control = nil
      protocolVersion = nil
    case .press, .release:
      guard let control = Control(rawValue: bytes[1]) else { return nil }
      self.control = control
      protocolVersion = nil
    case .sleep, .wake:
      control = nil
      protocolVersion = Int(bytes[1])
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

/// Finds the firmware's frames in the 48 kHz input and decodes them, and hears the pilot and its
/// pitch. Ported from the analyzer of the spike `spike/faster-link` (ADR 10).
struct MicDataReceiver {
  private static let n = MicData.samplesPerStep
  /// How often the pitches are measured while frames come in, in samples: 24 times a step.
  private static let hop = 4
  private static let perStep = n / hop
  /// The block over which the noise and the pilot are measured: 20 ms.
  private static let block = 960
  /// Between the data and the pilot: nothing is sent there, only what spills over.
  private static let noiseHz = [17250.0, 17500.0]
  /// The weakest data and pilot counted, as a sine's amplitude, and how far above the noise
  /// they must be.
  private static let minAmplitude = 30.0
  private static let margin = 3.0
  /// The pilot must be this many times stronger than the noise, and at least this share of its
  /// usual strength, so a short blip doesn't count while loud speech doesn't drown it.
  private static let pilotMargin = 3.0
  private static let pilotFloor = 1.0 / 3
  /// How fast the usual strength follows the pilot, per 20 ms: about a second to settle.
  private static let pilotLearning = 0.05
  /// How many sync steps must have the right pitch as the strongest. On the line each step
  /// blurs into the next, so how clean a step sounds says less than which pitch wins.
  private static let syncMatches = MicData.syncSteps.count - 2
  /// Measurements kept: a whole frame and some.
  private static let kept = 1024
  /// Events remembered, so a copy that arrives after newer events is still known as a copy.
  private static let rememberedEvents = 8
  /// How long after the mic woke up the same message still counts as its copy, in samples. A mic
  /// that switched on counts its events from the start again, so an older one is a new start.
  private static let wakeCopyWithin = 2 * MicData.rate

  /// Whether the pilot was in the latest 20 ms: the handle is held.
  private(set) var pilot = false
  /// How far the handle is squeezed, from the pilot's pitch in the latest 20 ms: 0 just held
  /// to 255 fully squeezed, and 0 while it is released.
  private(set) var position = 0
  /// The pilot's usual strength, learned from every block where it clears the noise, so it
  /// follows the input volume down as well as up. 0 until the pilot is first heard.
  private(set) var usualPilot = 0.0
  /// Frames whose CRC held, and frames whose sync was clear but whose message was beyond repair.
  private(set) var intactFrames = 0
  private(set) var damagedFrames = 0

  private var history = [Double](repeating: 0, count: n)
  private var at = 0
  private var sample = 0
  private let rotation: [(re: Double, im: Double)]
  private var bins: [(re: Double, im: Double)]
  /// For every hop: each pitch's amplitude, their sum, and the strongest pitch.
  private var amplitudes: [[Float]]
  private var sums = [Float](repeating: 1, count: kept)
  private var strongest = [Int](repeating: 0, count: kept)
  private var hops = 0
  private var skipUntil = 0
  private var threshold = minAmplitude * margin
  private var blockSamples = [Double]()
  private var events = [Int]()
  private var wokeAt: Int?

  init() {
    rotation = MicData.pitches.map {
      let angle = 2 * Double.pi * (Double(Self.n) * $0 / Double(MicData.rate)) / Double(Self.n)
      return (cos(angle), sin(angle))
    }
    bins = Array(repeating: (0, 0), count: MicData.pitches.count)
    amplitudes = Array(repeating: [Float](repeating: 0, count: Self.kept), count: MicData.pitches.count)
    blockSamples.reserveCapacity(Self.block)
  }

  /// The new messages in `samples`. A repeated copy of an event is left out; state messages
  /// always count.
  mutating func process(_ samples: [Int16]) -> [MicMessage] {
    var messages = [MicMessage]()
    for value in samples {
      let x = Double(value)
      if let message = step(x) { messages.append(message) }
      blockSamples.append(x)
      if blockSamples.count == Self.block {
        measure(blockSamples)
        blockSamples.removeAll(keepingCapacity: true)
      }
    }
    return messages.filter { message in
      guard message.kind != .state else { return true }
      if message.kind == .wake {
        // The mic started again and numbers its events from the start: forget the old ones.
        if let wokeAt, sample - wokeAt < Self.wakeCopyWithin, events.contains(message.number) {
          return false
        }
        wokeAt = sample
        events = [message.number]
        return true
      }
      if events.contains(message.number) { return false }
      events.append(message.number)
      if events.count > Self.rememberedEvents { events.removeFirst() }
      return true
    }
  }

  /// Moves the 2 ms window on by one sample, and every `hop` samples looks for a frame that
  /// has just ended.
  private mutating func step(_ x: Double) -> MicMessage? {
    let old = history[at]
    history[at] = x
    at = (at + 1) % Self.n
    for i in bins.indices {
      let re = bins[i].re + x - old
      let im = bins[i].im
      bins[i] = (re * rotation[i].re - im * rotation[i].im, re * rotation[i].im + im * rotation[i].re)
    }
    sample += 1
    guard sample % Self.hop == 0 else { return nil }
    let slot = hops % Self.kept
    var sum: Float = 1
    var top = 0
    for i in bins.indices {
      let amplitude = Float((bins[i].re * bins[i].re + bins[i].im * bins[i].im).squareRoot() * 2 / Double(Self.n))
      amplitudes[i][slot] = amplitude
      sum += amplitude
      if amplitude > amplitudes[top][slot] { top = i }
    }
    sums[slot] = sum
    strongest[slot] = top
    hops += 1
    // The sync ends here if a frame ends now, with half a step to spare for the fine timing.
    let end = hops - 1 - MicData.payloadSteps * Self.perStep - Self.perStep / 2
    // The fine timing below reaches half a step before the first sync step.
    let oldest = end - Self.perStep / 2 - Self.perStep * (MicData.syncSteps.count - 1)
    guard end >= skipUntil, oldest >= max(0, hops - Self.kept),
      matches(end) >= Self.syncMatches, level(end) > Float(threshold)
    else { return nil }
    // Fine timing: where the sync steps stand out most clearly, within half a step.
    let around = (end - Self.perStep / 2)...(end + Self.perStep / 2)
    let best = around.max { score($0) < score($1) }!
    guard best == end else { return nil }
    skipUntil = end + Self.perStep / 2 + 1
    let payload = (1...MicData.payloadSteps).map { strongest[(end + $0 * Self.perStep) % Self.kept] }
    let (bytes, _, intact) = MicData.decodeSteps(payload)
    guard intact else {
      if matches(end) == MicData.syncSteps.count { damagedFrames += 1 }
      return nil
    }
    intactFrames += 1
    skipUntil = end + (MicData.payloadSteps + MicData.syncSteps.count) * Self.perStep - Self.perStep
    return MicMessage(bytes)
  }

  /// The hop whose window covers sync step `j` exactly, for a sync that ends at `end`.
  private func syncHop(_ end: Int, _ j: Int) -> Int {
    (end - (MicData.syncSteps.count - 1 - j) * Self.perStep) % Self.kept
  }

  private func matches(_ end: Int) -> Int {
    MicData.syncSteps.enumerated().filter { strongest[syncHop(end, $0.offset)] == $0.element }.count
  }

  private func level(_ end: Int) -> Float {
    MicData.syncSteps.enumerated().reduce(0) { $0 + amplitudes[$1.element][syncHop(end, $1.offset)] }
      / Float(MicData.syncSteps.count)
  }

  /// How much of each sync step's sound is at its pitch.
  private func score(_ end: Int) -> Float {
    MicData.syncSteps.enumerated().reduce(0) {
      let slot = syncHop(end, $1.offset)
      return $0 + amplitudes[$1.element][slot] / sums[slot]
    }
  }

  private mutating func measure(_ block: [Double]) {
    let noise = Self.noiseHz.map { Self.amplitude(block, $0) }.reduce(0, +) / Double(Self.noiseHz.count)
    let levels = MicData.pilotPitches.map { Self.amplitude(block, $0) }
    let index = levels.indices.max { levels[$0] < levels[$1] }!
    let pilotLevel = levels[index]
    let clearsNoise = pilotLevel > max(noise, Self.minAmplitude) * Self.pilotMargin
    if clearsNoise {
      usualPilot = usualPilot == 0 ? pilotLevel : usualPilot + (pilotLevel - usualPilot) * Self.pilotLearning
    }
    pilot = clearsNoise && pilotLevel >= usualPilot * Self.pilotFloor
    let steps = MicData.pilotPitches.count - 1
    position = pilot ? (index * 255 + steps / 2) / steps : 0
    threshold = max(noise, Self.minAmplitude) * Self.margin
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
