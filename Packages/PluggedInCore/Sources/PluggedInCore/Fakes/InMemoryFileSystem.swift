#if DEBUG
    import Foundation

    public actor InMemoryFileSystem: RemoteFileSystem {
        private enum Node {
            case file(Data)
            case folder
        }

        private let home: RemotePath
        private var nodes: [RemotePath: Node]

        public init(
            home: String = "/Users/demo",
            files: [String: String] = ["notes.txt": "Hello"],
            folders: [String] = []
        ) {
            guard let home = RemotePath(home) else { preconditionFailure("Invalid home folder") }
            var nodes: [RemotePath: Node] = [:]
            var folder: RemotePath? = home
            while let current = folder {
                nodes[current] = .folder
                folder = current.parent
            }
            for (name, text) in files {
                guard let path = home.appending(name) else { preconditionFailure("Invalid file name") }
                nodes[path] = .file(Data(text.utf8))
            }
            for name in folders {
                guard let path = home.appending(name) else { preconditionFailure("Invalid folder name") }
                nodes[path] = .folder
            }
            self.home = home
            self.nodes = nodes
        }

        /// A home folder with a few kinds of files, for the demo.
        public static var demo: InMemoryFileSystem {
            InMemoryFileSystem(
                files: [
                    "notes.txt": "Hello", "IMG_4021.jpg": "", "Invoice.pdf": "", "Budget.xlsx": "",
                    "Interview.m4a": "", "backup.zip": "", "main.swift": "print(1)",
                ],
                folders: ["Desktop", "Documents", "Pictures"]
            )
        }

        public func homeDirectory() -> RemotePath { home }

        public func contents(of folder: RemotePath) throws -> [RemoteFile] {
            guard case .folder = try node(at: folder) else { throw RemoteFileError.notFound }
            return nodes.filter { $0.key.parent == folder }.map { path, node in
                switch node {
                case .file(let data): RemoteFile(path: path, kind: .file, size: Int64(data.count))
                case .folder: RemoteFile(path: path, kind: .folder)
                }
            }
        }

        public func read(_ file: RemotePath, maximumBytes: Int) throws -> Data {
            guard case .file(let data) = try node(at: file) else { throw RemoteFileError.notFound }
            return data.prefix(maximumBytes)
        }

        public func download(
            _ file: RemotePath,
            to destination: URL,
            maximumBytes: Int64?,
            progress: @escaping TransferProgress
        ) throws {
            let data = try read(file, maximumBytes: .max)
            try data.write(to: destination, options: .withoutOverwriting)
            progress(Int64(data.count), Int64(data.count))
        }

        public func upload(
            _ source: URL,
            to destination: RemotePath,
            permissions: UInt16?,
            progress: @escaping TransferProgress
        ) throws {
            let data = try Data(contentsOf: source)
            try add(.file(data), at: destination)
            progress(Int64(data.count), Int64(data.count))
        }

        public func createFolder(at path: RemotePath) throws {
            try add(.folder, at: path)
        }

        public func move(_ source: RemotePath, to destination: RemotePath) throws {
            _ = try node(at: source)
            guard nodes[destination] == nil else { throw RemoteFileError.alreadyExists }
            let depth = source.components.count
            for (path, node) in nodes where path.components.starts(with: source.components) {
                let moved = path.components.dropFirst(depth).reduce(destination) { $0.appending($1) ?? $0 }
                nodes[path] = nil
                nodes[moved] = node
            }
        }

        public func delete(_ file: RemoteFile) throws {
            _ = try node(at: file.path)
            guard !nodes.keys.contains(where: { $0.parent == file.path }) else {
                throw RemoteFileError.folderNotEmpty
            }
            nodes[file.path] = nil
        }

        public func close() {}

        private func node(at path: RemotePath) throws -> Node {
            guard let node = nodes[path] else { throw RemoteFileError.notFound }
            return node
        }

        private func add(_ node: Node, at path: RemotePath) throws {
            guard nodes[path] == nil else { throw RemoteFileError.alreadyExists }
            guard let parent = path.parent, case .folder = nodes[parent] else {
                throw RemoteFileError.notFound
            }
            nodes[path] = node
        }
    }
#endif
