//
//  ColorDataService.swift
//  Lyric Fever
//
//  Created by Avi Wadhwa on 2025-08-04.
//
import CoreData

@MainActor
class ColorDataService {
    private static func existingMapping(for trackID: String) -> IDToColor? {
        let fetchRequest: NSFetchRequest<IDToColor> = IDToColor.fetchRequest()
        fetchRequest.predicate = NSPredicate(format: "id == %@", trackID)
        fetchRequest.fetchLimit = 1
        return try? ViewModel.shared.coreDataContainer.viewContext.fetch(fetchRequest).first
    }

    static func storedColor(for trackID: String) -> Int32? {
        existingMapping(for: trackID)?.songColor
    }

    static func saveColorToCoreData(trackID: String, songColor: Int32) {
        // Update the existing row if there is one: inserting a second row per track left
        // setBackgroundColor() (which reads the first match) showing the older colour.
        let context = ViewModel.shared.coreDataContainer.viewContext
        let newColorMapping = existingMapping(for: trackID) ?? IDToColor(context: context)
        newColorMapping.id = trackID
        newColorMapping.songColor = songColor
        do {
            try ViewModel.shared.coreDataContainer.viewContext.save()
            print("ColorDataService: Successfully saved color \(songColor) for trackID \(trackID)")
        } catch {
            print("ColorDataService: Couldn't save color mapping to CoreData: \(error)")
        }
    }
}
