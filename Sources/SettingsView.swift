import SwiftUI

struct SettingsView: View {
    @AppStorage("destinationFolder") private var destinationFolder: String = ""
    
    var body: some View {
        VStack(spacing: 20) {
            Text("OneHop Settings")
                .font(.headline)
            
            VStack(alignment: .leading) {
                Text("Destination Folder:")
                HStack {
                    Text(destinationFolder.isEmpty ? "Not path set" : destinationFolder)
                        .lineLimit(1)
                        .truncationMode(.middle)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(8)
                        .background(Color.gray.opacity(0.1))
                        .cornerRadius(6)
                    
                    Button("Select...") {
                        selectFolder()
                    }
                }
            }
            .padding()
            
            Button("Done") {
                NSApp.keyWindow?.close()
            }
            .keyboardShortcut(.defaultAction)
        }
        .padding()
        .frame(width: 400)
    }
    
    private func selectFolder() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = false
        
        if panel.runModal() == .OK {
            if let url = panel.url {
                destinationFolder = url.path
            }
        }
    }
}
