import Accelerate
import AVFoundation
import Foundation

enum AudioSpectrumAnalyzer {
  static let bands = 16
  static let framesPerSecond = 20
  static let maxDuration = 12 * 60
  private static let windowSize = 2048
  private static let logSize: vDSP_Length = 11

  static func analyze(_ url: URL) throws -> Data {
    let file = try AVAudioFile(forReading: url, commonFormat: .pcmFormatFloat32, interleaved: false)
    let sampleRate = file.processingFormat.sampleRate
    let channels = Int(file.processingFormat.channelCount)
    let strideFrames = Int((sampleRate / Double(framesPerSecond)).rounded())
    guard channels > 0, strideFrames > 0,
          let buffer = AVAudioPCMBuffer(
            pcmFormat: file.processingFormat,
            frameCapacity: AVAudioFrameCount(max(strideFrames, windowSize))
          ),
          let setup = vDSP_create_fftsetup(logSize, FFTRadix(kFFTRadix2)) else {
      return Data()
    }
    defer { vDSP_destroy_fftsetup(setup) }

    let half = windowSize / 2
    let nyquist = min(12_000, sampleRate / 2)
    let lower = min(45, nyquist / 2)
    let ranges = (0..<bands).map { band -> Range<Int> in
      let low = lower * pow(nyquist / lower, Double(band) / Double(bands))
      let high = lower * pow(nyquist / lower, Double(band + 1) / Double(bands))
      let first = min(half - 1, max(1, Int((low * Double(windowSize) / sampleRate).rounded())))
      let last = min(half, max(first + 1, Int((high * Double(windowSize) / sampleRate).rounded())))
      return first..<last
    }

    var window = [Float](repeating: 0, count: windowSize)
    vDSP_hann_window(&window, vDSP_Length(windowSize), Int32(vDSP_HANN_NORM))
    var real = [Float](repeating: 0, count: half)
    var imaginary = real
    var power = real
    var smoothed = [Float](repeating: 0, count: bands)
    var spectrum = Data()
    let frameCount = min(maxDuration * framesPerSecond, Int(ceil(Double(file.length) / Double(strideFrames))))
    spectrum.reserveCapacity(frameCount * bands)

    for _ in 0..<frameCount {
      try Task.checkCancellation()
      try file.read(into: buffer, frameCount: AVAudioFrameCount(strideFrames))
      guard buffer.frameLength > 0, let samples = buffer.floatChannelData else { break }
      let sampleCount = min(Int(buffer.frameLength), windowSize)
      let channelScale = 1 / Float(channels)

      real.withUnsafeMutableBufferPointer { realBuffer in
        imaginary.withUnsafeMutableBufferPointer { imaginaryBuffer in
          for index in 0..<half {
            let even = index * 2
            let odd = even + 1
            var evenSample: Float = 0
            var oddSample: Float = 0
            for channel in 0..<channels {
              if even < sampleCount { evenSample += samples[channel][even] }
              if odd < sampleCount { oddSample += samples[channel][odd] }
            }
            realBuffer[index] = evenSample * channelScale * window[even]
            imaginaryBuffer[index] = oddSample * channelScale * window[odd]
          }
          var split = DSPSplitComplex(realp: realBuffer.baseAddress!, imagp: imaginaryBuffer.baseAddress!)
          vDSP_fft_zrip(setup, &split, 1, logSize, FFTDirection(FFT_FORWARD))
          vDSP_zvmags(&split, 1, &power, 1, vDSP_Length(half))
        }
      }

      for (band, bins) in ranges.enumerated() {
        let peak = power[bins].max() ?? 0
        let amplitude = sqrt(peak) * 2 / Float(windowSize)
        let decibels = 20 * log10(max(amplitude, 0.000_001))
        let level = min(1, max(0, (decibels + 60) / 54))
        smoothed[band] += (level - smoothed[band]) * (level > smoothed[band] ? 0.82 : 0.28)
        spectrum.append(UInt8((smoothed[band] * 255).rounded()))
      }
    }
    return spectrum
  }
}
