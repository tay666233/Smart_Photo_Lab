import SwiftUI

struct ContentView: View {
    @StateObject private var store = PhotoLibraryStore()

    var body: some View {
        NavigationSplitView {
            SidebarView(store: store)
                .navigationSplitViewColumnWidth(min: 280, ideal: 312, max: 360)
        } detail: {
            PhotoReviewDetailView(store: store)
        }
        .navigationTitle("Smart Photo Lab")
        .toolbar {
            ToolbarItemGroup {
                Button {
                    store.chooseFolder()
                } label: {
                    Label("Choose Folder", systemImage: "folder.badge.plus")
                }

                Button {
                    store.startScan()
                } label: {
                    Label("Scan", systemImage: "viewfinder")
                }
                .disabled(store.selectedFolder == nil || store.isScanning)

                Button {
                    store.revealSelectedFolder()
                } label: {
                    Label("Reveal Folder", systemImage: "arrow.up.forward.app")
                }
                .disabled(store.selectedFolder == nil)
            }
        }
        .alert("Smart Photo Lab", isPresented: errorBinding) {
            Button("OK", role: .cancel) {
                store.errorMessage = nil
            }
        } message: {
            Text(store.errorMessage ?? "")
        }
        .frame(minWidth: 1120, minHeight: 760)
    }

    private var errorBinding: Binding<Bool> {
        Binding(
            get: { store.errorMessage != nil },
            set: { isPresented in
                if !isPresented {
                    store.errorMessage = nil
                }
            }
        )
    }
}

#Preview {
    ContentView()
}
