//
//  DataExportView.swift
//  TrackApp-IOS
//
//  Ajustes › Copia de datos: estado de la exportación automática, exportar a
//  mano, compartir el JSON y elegir la carpeta de iCloud Drive donde se copia.
//

import SwiftUI
import SwiftData
import UniformTypeIdentifiers

struct DataExportView: View {
    @Environment(\.modelContext) private var context
    @Environment(HealthMetricsStore.self) private var health
    @Environment(FoodTotalsStore.self) private var foodTotals

    @State private var lastExportAt = DataExporter.lastExportAt
    @State private var fileSize: Int?
    @State private var isExporting = false
    @State private var errorMessage: String?
    @State private var choosingFolder = false
    @State private var folderName = ExportFolder.displayName
    @State private var folderLastCopyAt = ExportFolder.lastCopyAt
    @State private var folderError = ExportFolder.lastError

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Metrics.sectionSpacing) {
                Text("Una copia legible de todo tu histórico: comidas, entrenos, suplementos, analíticas, datos de Salud del último año y el cálculo del objetivo. Sirve para consultarlo desde el Mac y como copia de seguridad.")
                    .font(.body(14))
                    .foregroundStyle(Color.mutedForeground)

                exportSection
                folderSection
            }
            .frame(maxWidth: Metrics.contentMaxWidth)
            .frame(maxWidth: .infinity)
            .padding(.horizontal, Metrics.hPadding)
            .padding(.vertical, 20)
        }
        .screenBackground()
        .navigationTitle("Copia de datos")
        .navigationBarTitleDisplayMode(.large)
        .onAppear(perform: reload)
        .fileImporter(isPresented: $choosingFolder, allowedContentTypes: [.folder]) { result in
            switch result {
            case .success(let url):
                do {
                    try ExportFolder.choose(url)
                    reload()
                    exportNow()   // primera copia ya, sin esperar al próximo cierre
                } catch {
                    folderError = error.localizedDescription
                }
            case .failure(let error):
                folderError = error.localizedDescription
            }
        }
    }

    // MARK: - Exportación

    private var exportSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionHeader("Exportación")
            Card {
                VStack(alignment: .leading, spacing: 10) {
                    statusRow("Última copia", lastExportAt.map(ago) ?? "Nunca")
                    if let fileSize {
                        statusRow("Tamaño", ByteCountFormatter.string(fromByteCount: Int64(fileSize), countStyle: .file))
                    }
                    Text("Se actualiza sola al salir de la app si cambió algo, y como mucho cada hora.")
                        .font(.body(11))
                        .foregroundStyle(Color.mutedForeground)
                }
            }
            Button(action: exportNow) {
                Text(isExporting ? "Exportando…" : "Exportar ahora")
            }
            .buttonStyle(PrimaryButtonStyle())
            .disabled(isExporting)

            if fileSize != nil {
                ShareLink(item: DataExporter.exportURL) {
                    Label("Compartir archivo", systemImage: "square.and.arrow.up")
                }
                .buttonStyle(SecondaryButtonStyle())
            }
            if let errorMessage {
                Pill(text: errorMessage, color: .destructive)
            }
        }
    }

    // MARK: - Carpeta (iCloud Drive)

    private var folderSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionHeader("Copia en iCloud Drive")
            Card {
                VStack(alignment: .leading, spacing: 10) {
                    statusRow("Carpeta", folderName ?? "Sin elegir")
                    if folderName != nil {
                        statusRow("Última copia", folderLastCopyAt.map(ago) ?? "Todavía no")
                    }
                    Text("Elige una carpeta de iCloud Drive (por ejemplo, iCloud Drive › TrackApp). Cada exportación deja ahí el archivo y iCloud lo sincroniza con el Mac, también fuera de casa.")
                        .font(.body(11))
                        .foregroundStyle(Color.mutedForeground)
                }
            }
            Button(folderName == nil ? "Elegir carpeta" : "Cambiar carpeta") { choosingFolder = true }
                .buttonStyle(SecondaryButtonStyle())
            if folderName != nil {
                Button("Dejar de copiar en la carpeta", role: .destructive) {
                    ExportFolder.forget()
                    reload()
                }
                .font(.body(14, weight: .medium))
                .frame(maxWidth: .infinity)
            }
            if let folderError {
                Pill(text: folderError, color: .destructive)
            }
        }
    }

    /// `Fmt.relative` dice "dentro de 0 segundos" justo después de exportar.
    private func ago(_ date: Date) -> String {
        Date().timeIntervalSince(date) < 60 ? "Hace un momento" : Fmt.relative(date)
    }

    private func statusRow(_ label: String, _ value: String) -> some View {
        HStack {
            Text(label).font(.body(14)).foregroundStyle(Color.mutedForeground)
            Spacer(minLength: 8)
            Text(value).font(.body(14, weight: .medium)).foregroundStyle(Color.appForeground)
        }
    }

    // MARK: - Acciones

    private func exportNow() {
        isExporting = true
        errorMessage = nil
        Task {
            do {
                try await DataExporter.export(context: context, health: health, foodTotals: foodTotals)
            } catch {
                errorMessage = "No se pudo exportar: \(error.localizedDescription)"
            }
            isExporting = false
            reload()
        }
    }

    private func reload() {
        lastExportAt = DataExporter.lastExportAt
        fileSize = (try? DataExporter.exportURL.resourceValues(forKeys: [.fileSizeKey]))?.fileSize
        folderName = ExportFolder.displayName
        folderLastCopyAt = ExportFolder.lastCopyAt
        folderError = ExportFolder.lastError
    }
}
