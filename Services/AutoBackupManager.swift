import Foundation
import AppKit

public struct AutoBackupItem: Identifiable {
    public var id: String { filename }
    public let filename: String
    public let url: URL
    public let date: Date
    public let sizeInBytes: Int64
    
    public var formattedSize: String {
        let formatter = ByteCountFormatter()
        formatter.allowedUnits = [.useKB, .useMB, .useGB]
        formatter.countStyle = .file
        return formatter.string(fromByteCount: sizeInBytes)
    }
    
    public var formattedDate: String {
        let formatter = DateFormatter()
        formatter.dateStyle = .medium
        formatter.timeStyle = .medium
        return formatter.string(from: date)
    }
}

public class AutoBackupManager: ObservableObject {
    public static let shared = AutoBackupManager()
    
    private let fileManager = FileManager.default
    private let backupQueue = DispatchQueue(label: "com.createvideo.autobackup", qos: .utility)
    private var pendingBackupWorkItem: DispatchWorkItem?
    
    @Published public var backups: [AutoBackupItem] = []
    @Published public var totalSizeBytes: Int64 = 0
    @Published public var isBackingUp: Bool = false
    
    public var formattedTotalSize: String {
        let formatter = ByteCountFormatter()
        formatter.allowedUnits = [.useKB, .useMB, .useGB]
        formatter.countStyle = .file
        return formatter.string(fromByteCount: totalSizeBytes)
    }
    
    public var backupsDirectory: URL {
        let appSupport = fileManager.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
        let dir = appSupport.appendingPathComponent("CreateVideo/Backups", isDirectory: true)
        if !fileManager.fileExists(atPath: dir.path) {
            try? fileManager.createDirectory(at: dir, withIntermediateDirectories: true, attributes: nil)
        }
        return dir
    }
    
    private init() {
        refreshBackupList()
    }
    
    // MARK: - Planification Anti-Rebond selon la Fréquence
    
    public func scheduleAutoBackup(delaySeconds: Double = 5.0) {
        let preferences = PreferencesService.shared
        guard preferences.isAutoBackupEnabled else { return }
        
        let frequency = preferences.autoBackupFrequency
        guard frequency != .manualOnly else { return }
        
        // Vérification de la fréquence
        if frequency == .hourly {
            if let newest = backups.first, Date().timeIntervalSince(newest.date) < 3600 {
                return
            }
        } else if frequency == .daily {
            if let newest = backups.first, Calendar.current.isDateInToday(newest.date) {
                return
            }
        }
        
        pendingBackupWorkItem?.cancel()
        
        let workItem = DispatchWorkItem { [weak self] in
            self?.performBackupNow()
        }
        
        pendingBackupWorkItem = workItem
        backupQueue.asyncAfter(deadline: .now() + delaySeconds, execute: workItem)
    }
    
    // MARK: - Exécution Immédiate
    
    public func performBackupNow() {
        backupQueue.async { [weak self] in
            guard let self = self else { return }
            
            DispatchQueue.main.async {
                self.isBackingUp = true
            }
            
            defer {
                DispatchQueue.main.async {
                    self.isBackingUp = false
                    self.refreshBackupList()
                }
            }
            
            let dateFormatter = DateFormatter()
            dateFormatter.dateFormat = "yyyy-MM-dd_HH-mm-ss"
            let dateStr = dateFormatter.string(from: Date())
            let filename = "AutoBackup-\(dateStr).createvideo"
            let destinationURL = self.backupsDirectory.appendingPathComponent(filename)
            
            do {
                try BackupService.shared.exportBackup(to: destinationURL)
                print("AutoBackup réussi : \(filename)")
                self.purgeOldBackups()
            } catch {
                print("Erreur AutoBackup : \(error.localizedDescription)")
            }
        }
    }
    
    // MARK: - Rétention personnalisée (Jours & Nombre max)
    
    public func purgeOldBackups() {
        let preferences = PreferencesService.shared
        let retentionDays = preferences.autoBackupRetentionDays
        let maxItems = preferences.autoBackupMaxCount
        
        let cutoffDate: Date? = retentionDays > 0 ? Date().addingTimeInterval(-Double(retentionDays) * 24 * 60 * 60) : nil
        
        guard let files = try? fileManager.contentsOfDirectory(at: backupsDirectory, includingPropertiesForKeys: [.contentModificationDateKey, .fileSizeKey], options: [.skipsHiddenFiles]) else {
            return
        }
        
        // Trier par date décroissante (les plus récents en premier)
        let sortedFiles = files.filter { $0.pathExtension == "createvideo" }.sorted {
            let d1 = (try? $0.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate ?? Date.distantPast
            let d2 = (try? $1.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate ?? Date.distantPast
            return d1 > d2
        }
        
        for (index, file) in sortedFiles.enumerated() {
            let modDate = (try? file.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate ?? Date()
            
            let isTooOld = cutoffDate.map { modDate < $0 } ?? false
            let isOverMaxCount = maxItems > 0 ? (index >= maxItems) : false
            
            if isTooOld || isOverMaxCount {
                try? fileManager.removeItem(at: file)
            }
        }
    }
    
    // MARK: - Gestion de l'historique
    
    public func refreshBackupList() {
        backupQueue.async { [weak self] in
            guard let self = self else { return }
            
            var items: [AutoBackupItem] = []
            var totalSize: Int64 = 0
            
            if let files = try? self.fileManager.contentsOfDirectory(at: self.backupsDirectory, includingPropertiesForKeys: [.contentModificationDateKey, .fileSizeKey], options: [.skipsHiddenFiles]) {
                for file in files where file.pathExtension == "createvideo" {
                    let resources = try? file.resourceValues(forKeys: [.contentModificationDateKey, .fileSizeKey])
                    let date = resources?.contentModificationDate ?? Date()
                    let size = Int64(resources?.fileSize ?? 0)
                    
                    totalSize += size
                    items.append(AutoBackupItem(
                        filename: file.lastPathComponent,
                        url: file,
                        date: date,
                        sizeInBytes: size
                    ))
                }
            }
            
            items.sort { $0.date > $1.date }
            
            DispatchQueue.main.async {
                self.backups = items
                self.totalSizeBytes = totalSize
            }
        }
    }
    
    public func deleteBackup(item: AutoBackupItem) {
        try? fileManager.removeItem(at: item.url)
        refreshBackupList()
    }
    
    public func clearAllBackups() {
        guard let files = try? fileManager.contentsOfDirectory(at: backupsDirectory, includingPropertiesForKeys: nil, options: []) else { return }
        for file in files {
            try? fileManager.removeItem(at: file)
        }
        refreshBackupList()
    }
    
    public func restoreBackup(item: AutoBackupItem) throws {
        try BackupService.shared.importBackup(from: item.url)
    }
    
    public func openBackupsInFinder() {
        NSWorkspace.shared.selectFile(nil, inFileViewerRootedAtPath: backupsDirectory.path)
    }
}
