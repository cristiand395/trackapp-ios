//
//  AvatarButton.swift
//  TrackApp-IOS
//
//  Avatar circular (arriba a la derecha, estilo Apple Health). Tócalo para elegir tu
//  foto; se guarda reescalada en AppSettings.
//

import SwiftUI
import PhotosUI

struct AvatarButton: View {
    @Environment(AppSettings.self) private var settings
    @State private var pickerItem: PhotosPickerItem?

    var size: CGFloat = 40

    var body: some View {
        PhotosPicker(selection: $pickerItem, matching: .images) {
            avatar
        }
        .onChange(of: pickerItem) { _, newItem in
            Task { await load(newItem) }
        }
        .accessibilityLabel("Tu avatar")
    }

    @ViewBuilder
    private var avatar: some View {
        if let data = settings.avatarData, let image = UIImage(data: data) {
            Image(uiImage: image)
                .resizable()
                .scaledToFill()
                .frame(width: size, height: size)
                .clipShape(.circle)
                .overlay(Circle().strokeBorder(Color.hairline, lineWidth: 1))
        } else {
            Image(systemName: "person.crop.circle.fill")
                .resizable()
                .scaledToFit()
                .frame(width: size, height: size)
                .foregroundStyle(Color.mutedForeground)
                .background(Color.muted, in: .circle)
        }
    }

    private func load(_ item: PhotosPickerItem?) async {
        guard let item, let data = try? await item.loadTransferable(type: Data.self),
              let image = UIImage(data: data) else { return }
        let resized = image.downscaled(maxDimension: 240)
        let jpeg = resized.jpegData(compressionQuality: 0.8)
        await MainActor.run { settings.avatarData = jpeg }
    }
}

private extension UIImage {
    /// Reescala manteniendo proporción para que el lado mayor sea `maxDimension`.
    func downscaled(maxDimension: CGFloat) -> UIImage {
        let maxSide = max(size.width, size.height)
        guard maxSide > maxDimension else { return self }
        let scale = maxDimension / maxSide
        let newSize = CGSize(width: size.width * scale, height: size.height * scale)
        let renderer = UIGraphicsImageRenderer(size: newSize)
        return renderer.image { _ in draw(in: CGRect(origin: .zero, size: newSize)) }
    }
}
