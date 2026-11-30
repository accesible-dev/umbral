// SPDX-License-Identifier: MIT
import Foundation
import CoreGraphics

/// Imagen PPM (P6) tal como la escribe `screendump` de QEMU.
///
/// QEMU detiene la máquina virtual mientras guarda la captura. En PNG tiene
/// que comprimirla (decenas de milisegundos, y el sonido se corta); en PPM
/// solo copia la memoria de vídeo, así que la pausa es mínima.
public enum PPMImage {
    public enum DecodeError: Error { case invalid }

    /// Lee un PPM binario (P6, 8 bits por canal).
    public static func decode(_ data: Data) throws -> (width: Int, height: Int, rgb: Data) {
        var index = data.startIndex
        func readToken() throws -> String {
            // Salta espacios y comentarios (#…).
            while index < data.endIndex {
                let c = data[index]
                if c == UInt8(ascii: "#") {
                    while index < data.endIndex, data[index] != 0x0A { index += 1 }
                } else if c == 0x20 || c == 0x0A || c == 0x0D || c == 0x09 {
                    index += 1
                } else { break }
            }
            var token = [UInt8]()
            while index < data.endIndex {
                let c = data[index]
                if c == 0x20 || c == 0x0A || c == 0x0D || c == 0x09 { break }
                token.append(c); index += 1
            }
            guard !token.isEmpty else { throw DecodeError.invalid }
            return String(decoding: token, as: UTF8.self)
        }
        guard try readToken() == "P6",
              let width = Int(try readToken()), let height = Int(try readToken()),
              let maxValue = Int(try readToken()), maxValue == 255,
              width > 0, height > 0, width <= 16384, height <= 16384 else { throw DecodeError.invalid }
        index += 1   // un único espacio tras la cabecera
        let count = width * height * 3
        guard data.endIndex - index >= count else { throw DecodeError.invalid }
        return (width, height, data.subdata(in: index..<(index + count)))
    }

    /// Crea una imagen de Core Graphics a partir de un archivo PPM.
    public static func cgImage(contentsOf url: URL) throws -> CGImage {
        let (w, h, rgb) = try decode(try Data(contentsOf: url))
        guard let provider = CGDataProvider(data: rgb as CFData),
              let image = CGImage(width: w, height: h, bitsPerComponent: 8, bitsPerPixel: 24,
                                  bytesPerRow: w * 3, space: CGColorSpaceCreateDeviceRGB(),
                                  bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.none.rawValue),
                                  provider: provider, decode: nil, shouldInterpolate: false,
                                  intent: .defaultIntent) else { throw DecodeError.invalid }
        return image
    }
}
