//
//  FinalTruncationView.swift
//  Lyric Fever
//
//  Created by Avi Wadhwa on 2025-07-26.
//

import SwiftUI



struct FinalTruncationView: View {
    @Environment(\.dismiss) var dismiss
    @AppStorage("truncationLength") var truncationLength = 40
    @Environment(\.controlActiveState) var controlActiveState
    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            StepView(title: "Set the Lyric Size", description: "This depends on how much free space you have in your menu bar!")
            
            HStack {
                Spacer()
                if truncationLength >= 30 {
                    Image("\(truncationLength)")
                        .resizable()
                        .scaledToFit()
                        .clipShape(RoundedRectangle(cornerRadius: 10))
                } else {
                    // Only the original 30–60 settings have bundled screenshots.
                    let font = NSFont.menuBarFont(ofSize: 0)
                    let sample = MenubarText.fitted("Lyric Fever • ABCDEFGHIJKLMNOPQRSTUVWXYZ",
                                                    limit: truncationLength, width: MenubarText.widthBudget, font: font)
                    Text(verbatim: sample ?? "Lyric Fever")
                        .font(Font(font))
                        .padding(8)
                        .background(.regularMaterial, in: .rect(cornerRadius: 10))
                }
                Spacer()
            }
            
            HStack {
                Spacer()
                Picker("Truncation Length", selection: $truncationLength) {
                    ForEach(MenubarText.lengths, id:\.self) { oneThing in
                        Text("\(oneThing) Characters")
                    }
                }
                .pickerStyle(.radioGroup)
                Spacer()
            }
            
            HStack {
                Button("Back") {
                    dismiss()
                }
                Spacer()
                Button("Done") {
                    NSApplication.shared.keyWindow?.close()
                    
                }
                .buttonStyle(.borderedProminent)
            }
            .padding(.vertical, 15)
            
        }
        .onAppear {
            if !MenubarText.lengths.contains(truncationLength) {
                truncationLength = 40
            }
        }
        .padding(.horizontal, 20)
        .navigationBarBackButtonHidden(true)
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.willCloseNotification)) { newValue in
            dismiss()
            dismiss()
            dismiss()
        }
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.willMiniaturizeNotification)) { newValue in
            dismiss()
            dismiss()
            dismiss()
        }
    }
}
