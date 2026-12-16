//
//  NetEaseEapiClient.swift
//  Lyric Fever
//
//  NetEase's real lyrics endpoint requires their "eapi" request-signing scheme (not
//  something documented — reverse-engineered, same as this codebase's Spotify HOTP token
//  generation). Ported from MxIris-LyricsX-Project/LyricsKit's NetEaseEapiClient.swift
//  (https://github.com/MxIris-LyricsX-Project/LyricsKit), adapted to this codebase's plain
//  URLSession networking instead of LyricsKit's own HTTPClient/Endpoint abstractions.
//
//  This file is a modified version of a file from LyricsKit and, unlike the rest of
//  this project, is licensed under the Mozilla Public License, v. 2.0. This Source Code
//  Form is subject to the terms of the MPL: if a copy of the MPL was not distributed with
//  this file, You can obtain one at https://mozilla.org/MPL/2.0/.
//  Original source: https://github.com/MxIris-LyricsX-Project/LyricsKit
//

import Foundation
import CryptoSwift

enum NetEaseEapiError: Error {
    case badURL
    case encodingFailed
}

enum NetEaseEapiClient {
    private static let eapiKey: [UInt8] = Array("e82ckenh8dichen8".utf8)
    private static let userAgent = "Mozilla/5.0 (Linux; Android 9; PCT-AL10) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/70.0.3538.64 HuaweiBrowser/10.0.3.311 Mobile Safari/537.36"

    static func post(url urlString: String, payload: [String: String], session: URLSession) async throws -> Data {
        guard let url = URL(string: normalizeEapiURL(urlString)) else {
            throw NetEaseEapiError.badURL
        }

        let header = makeHeader()
        // The eapi request authenticates with a synthetic cookie built from these same
        // (mostly-empty) header fields, not a real logged-in session cookie — matching
        // LyricsKit's approach, this doesn't need whatever cookie the search step captured.
        let cookie = header.map { "\($0.key)=\($0.value)" }.joined(separator: "; ")
        let headerData = try JSONSerialization.data(withJSONObject: header)
        let headerString = String(data: headerData, encoding: .utf8) ?? "{}"

        var payloadWithHeader = payload
        payloadWithHeader["header"] = headerString

        let encryptedParams = try eApiParams(url: urlString, object: payloadWithHeader)
        let bodyString = "params=\(encryptedParams.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? "")"
        guard let bodyData = bodyString.data(using: .utf8) else {
            throw NetEaseEapiError.encodingFailed
        }

        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue(userAgent, forHTTPHeaderField: "User-Agent")
        request.setValue("https://music.163.com/", forHTTPHeaderField: "Referer")
        request.setValue(cookie, forHTTPHeaderField: "Cookie")
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        request.httpBody = bodyData

        let (data, _) = try await session.data(for: request)
        return data
    }

    private static func makeHeader() -> [String: String] {
        let nowMs = UInt64(Date().timeIntervalSince1970 * 1000)
        return [
            "__csrf": "",
            "appver": "8.0.0",
            "buildver": String(UInt64(Date().timeIntervalSince1970)),
            "channel": "",
            "deviceId": "",
            "mobilename": "",
            "resolution": "1920x1080",
            "os": "android",
            "osver": "",
            "requestId": "\(nowMs)_\(String(format: "%04d", Int.random(in: 0...999)))",
            "versioncode": "140",
            "MUSIC_U": "",
        ]
    }

    // Rewrites the API path component (e.g. weapi, api) to eapi, so the encrypted-params
    // endpoint is targeted regardless of the input flavor.
    private static func normalizeEapiURL(_ url: String) -> String {
        url.replacingOccurrences(of: #"\w*api"#, with: "eapi", options: .regularExpression)
    }

    private static func eApiParams(url: String, object: Any) throws -> String {
        let modifiedURL = url
            .replacingOccurrences(of: "https://interface3.music.163.com/e", with: "/")
            .replacingOccurrences(of: "https://interface.music.163.com/e", with: "/")

        let jsonData = try JSONSerialization.data(withJSONObject: object)
        let text = String(data: jsonData, encoding: .utf8) ?? "{}"

        let message = "nobody\(modifiedURL)use\(text)md5forencrypt"
        let digest = Array(message.utf8).md5().map { String(format: "%02x", $0) }.joined()
        let data = "\(modifiedURL)-36cd479b6b5-\(text)-36cd479b6b5-\(digest)"

        guard let dataBytes = data.data(using: .utf8) else {
            throw NetEaseEapiError.encodingFailed
        }
        let aes = try AES(key: eapiKey, blockMode: ECB(), padding: .pkcs7)
        let encrypted = try aes.encrypt(Array(dataBytes))
        return encrypted.map { String(format: "%02X", $0) }.joined()
    }
}
