//
//  MusicBrainzReply.swift
//  Lyric Fever
//
//  Created by Avi Wadhwa on 2025-08-05.
//


struct MusicBrainzReply: Decodable {
    let created: String
    let count, offset: Int
    let releases: [MusicBrainzRelease]
    
    enum CodingKeys: String, CodingKey {
        case created, count, offset, releases
    }
    
    init(from decoder: Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            self.created = try container.decode(String.self, forKey: .created)
            self.count = try container.decode(Int.self, forKey: .count)
            self.offset = try container.decode(Int.self, forKey: .offset)
            
            // Decode all releases and filter out "Bootleg" ones
            let allReleases = try container.decode([MusicBrainzRelease].self, forKey: .releases)
            self.releases = allReleases.filter { $0.status != "Bootleg" }
    }
    
    struct MusicBrainzRelease: Decodable {
        let id: String
        let status: String?
        let title: String?
        /// Names credited on the release (both the credited-as name and the artist's own name)
        let artistNames: [String]
        
        enum CodingKeys: String, CodingKey {
            case id, status, title
            case artistCredit = "artist-credit"
        }
        
        private struct ArtistCredit: Decodable {
            let name: String?
            let artist: Artist?
            struct Artist: Decodable {
                let name: String?
            }
        }
        
        init(from decoder: any Decoder) throws {
            
            let container = try decoder.container(keyedBy: CodingKeys.self)
            self.id = try container.decode(String.self, forKey: .id)
            self.status = try? container.decode(String.self, forKey: .status)
            self.title = try? container.decode(String.self, forKey: .title)
            let credits = (try? container.decode([ArtistCredit].self, forKey: .artistCredit)) ?? []
            self.artistNames = credits.flatMap { [$0.name, $0.artist?.name] }.compactMap { $0 }
        }
    }

}
