//
//  FlacPictureReader.swift
//  Lyric Fever
//
//  AVFoundation doesn't reliably surface the cover art embedded in FLAC files, so this reads
//  the file's PICTURE metadata block (type 6) directly. Only the metadata blocks at the start
//  of the file are read, never the audio frames.
//  https://xiph.org/flac/format.html#metadata_block_picture
//

import Foundation

enum FlacPictureReader {
    /// Image data of the best embedded picture (the front cover if there is one, otherwise the first).
    static func pictureData(at url: URL) -> Data? {
        guard let handle = try? FileHandle(forReadingFrom: url) else { return nil }
        defer { try? handle.close() }
        return pictureData(read: { count in (try? handle.read(upToCount: count)) ?? nil })
    }

    /// Reads sequentially through `read`, which returns up to `count` bytes (nil/empty at the end).
    static func pictureData(read: (Int) -> Data?) -> Data? {
        func exactly(_ count: Int) -> Data? {
            guard count >= 0, let data = read(count), data.count == count else { return nil }
            return Data(data)  // re-index from 0
        }
        func bigEndian(_ data: Data) -> Int {
            data.reduce(0) { ($0 << 8) | Int($1) }
        }

        guard let marker = exactly(4), marker == Data("fLaC".utf8) else { return nil }

        var best: (isFrontCover: Bool, data: Data)?
        var isLastBlock = false
        while !isLastBlock {
            guard let header = exactly(4) else { break }
            isLastBlock = header[0] & 0x80 != 0
            let blockType = header[0] & 0x7F
            let length = bigEndian(header.subdata(in: 1..<4))
            // A picture is realistically a few MB at most; skip anything absurd instead of allocating it
            guard blockType == 6, length < 50_000_000 else {
                guard skip(length, read: read) else { break }
                continue
            }
            guard let block = exactly(length), let picture = parsePictureBlock(block) else { break }
            if best == nil || (picture.isFrontCover && !best!.isFrontCover) {
                best = picture
            }
        }
        return best?.data
    }

    private static func skip(_ count: Int, read: (Int) -> Data?) -> Bool {
        var remaining = count
        while remaining > 0 {
            guard let chunk = read(min(remaining, 1 << 20)), !chunk.isEmpty else { return false }
            remaining -= chunk.count
        }
        return true
    }

    private static func parsePictureBlock(_ block: Data) -> (isFrontCover: Bool, data: Data)? {
        var offset = 0
        func u32() -> Int? {
            guard offset + 4 <= block.count else { return nil }
            defer { offset += 4 }
            return block.subdata(in: offset..<offset + 4).reduce(0) { ($0 << 8) | Int($1) }
        }
        guard let pictureType = u32(),
              let mimeLength = u32(), offset + mimeLength <= block.count else { return nil }
        offset += mimeLength
        guard let descriptionLength = u32(), offset + descriptionLength <= block.count else { return nil }
        offset += descriptionLength
        // width, height, colour depth, indexed-colour count
        guard u32() != nil, u32() != nil, u32() != nil, u32() != nil,
              let dataLength = u32(), dataLength > 0, offset + dataLength <= block.count else { return nil }
        return (pictureType == 3, block.subdata(in: offset..<offset + dataLength))
    }
}
