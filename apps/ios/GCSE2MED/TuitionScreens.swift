import PhotosUI
import SwiftUI
import UniformTypeIdentifiers

// MARK: - Picking and uploading work

/// A photo or file picked on the phone but not sent yet.
struct Picked: Identifiable {
    let id = UUID()
    var data: Data
    var name: String
    var type: String
    var size: Int { data.count }
    var isImage: Bool { type.hasPrefix("image/") }
}

/// Photos from the camera or library, or a PDF or Word file. Files go to
/// private buckets; nothing is public.
enum Uploads {
    static let maxBytes = 20 * 1024 * 1024
    static let docx = UTType(filenameExtension: "docx") ?? .data
    static let okTypes = ["image/jpeg", "image/png", "image/heic", "image/webp", "application/pdf", "application/vnd.openxmlformats-officedocument.wordprocessingml.document"]

    static func problem(_ p: Picked) -> String? {
        if p.size > maxBytes { return "\(p.name) is over 20 MB. Take a smaller photo or split the file." }
        if !okTypes.contains(p.type) { return "\(p.name) isn't a photo, PDF or Word file." }
        return nil
    }

    static func fromImage(_ image: UIImage) -> Picked? {
        guard let data = image.jpegData(compressionQuality: 0.7) else { return nil }
        return Picked(data: data, name: "photo-\(String(Int(Date().timeIntervalSince1970 * 1000), radix: 36)).jpg", type: "image/jpeg")
    }

    static func fromFile(_ url: URL) -> Picked? {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        guard let data = try? Data(contentsOf: url) else { return nil }
        let type = UTType(filenameExtension: url.pathExtension)?.preferredMIMEType ?? "application/octet-stream"
        // Re-encode HEIC and other photos so tutors can open them anywhere.
        if type.hasPrefix("image/"), type != "image/jpeg", type != "image/png", let image = UIImage(data: data), var p = fromImage(image) {
            p.name = url.deletingPathExtension().lastPathComponent + ".jpg"
            return p
        }
        return Picked(data: data, name: url.lastPathComponent, type: type)
    }

    private static func safe(_ name: String) -> String {
        let folded = name.decomposedStringWithCompatibilityMapping
        let replaced = folded.replacingOccurrences(of: "[^A-Za-z0-9_.\\-]+", with: "-", options: .regularExpression)
            .replacingOccurrences(of: "-+", with: "-", options: .regularExpression)
        let tail = String(replaced.suffix(80))
        return tail.isEmpty ? "file" : tail
    }

    static func upload(bucket: String, folder: String, files: [Picked]) async throws -> [StoredFile] {
        var out: [StoredFile] = []
        for p in files {
            if let problem = problem(p) { throw UploadError(message: problem) }
            let stamp = String(Int(Date().timeIntervalSince1970 * 1000), radix: 36)
            let random = String(UUID().uuidString.lowercased().prefix(5))
            let path = "\(folder)/\(stamp)-\(random)-\(safe(p.name))"
            do {
                try await API.shared.upload(bucket: bucket, path: path, data: p.data, contentType: p.type)
            } catch {
                throw UploadError(message: "Couldn't upload \(p.name). Check your connection and try again.")
            }
            out.append(StoredFile(path: path, name: p.name, size: p.size, type: p.type))
        }
        return out
    }
}

struct UploadError: LocalizedError {
    var message: String
    var errorDescription: String? { message }
}

/// Adds Camera, Photos and Files pickers to a view. `source` chooses which one opens.
enum PickSource: Identifiable { case camera, photos, files; var id: Self { self } }

struct Pickers: ViewModifier {
    @Binding var source: PickSource?
    var limit: Int
    let onPick: ([Picked]) -> Void
    let onError: (String) -> Void
    @State private var photoItems: [PhotosPickerItem] = []
    @State private var showPhotos = false
    @State private var showFiles = false
    @State private var showCamera = false

    func body(content: Content) -> some View {
        content
            .onChange(of: source) { _, s in
                guard let s else { return }
                source = nil
                switch s {
                case .camera:
                    if UIImagePickerController.isSourceTypeAvailable(.camera) { showCamera = true } else { onError("There's no camera on this device. Choose a photo instead.") }
                case .photos: showPhotos = true
                case .files: showFiles = true
                }
            }
            .photosPicker(isPresented: $showPhotos, selection: $photoItems, maxSelectionCount: min(10, limit), matching: .images)
            .onChange(of: photoItems) { _, items in
                guard !items.isEmpty else { return }
                photoItems = []
                Task {
                    var picked: [Picked] = []
                    for item in items {
                        if let data = try? await item.loadTransferable(type: Data.self), let image = UIImage(data: data), let p = Uploads.fromImage(image) { picked.append(p) }
                    }
                    onPick(picked)
                }
            }
            .fileImporter(isPresented: $showFiles, allowedContentTypes: [.pdf, Uploads.docx, .image], allowsMultipleSelection: true) { result in
                switch result {
                case .success(let urls): onPick(urls.compactMap(Uploads.fromFile))
                case .failure: onError("Couldn't open that file.")
                }
            }
            .fullScreenCover(isPresented: $showCamera) {
                CameraPicker { image in
                    if let image, let p = Uploads.fromImage(image) { onPick([p]) }
                }
                .ignoresSafeArea()
            }
    }
}

struct CameraPicker: UIViewControllerRepresentable {
    let done: (UIImage?) -> Void
    @Environment(\.dismiss) private var dismiss

    func makeUIViewController(context: Context) -> UIImagePickerController {
        let picker = UIImagePickerController()
        picker.sourceType = .camera
        picker.delegate = context.coordinator
        return picker
    }

    func updateUIViewController(_ controller: UIImagePickerController, context: Context) {}
    func makeCoordinator() -> Coordinator { Coordinator(self) }

    final class Coordinator: NSObject, UIImagePickerControllerDelegate, UINavigationControllerDelegate {
        let parent: CameraPicker
        init(_ parent: CameraPicker) { self.parent = parent }

        func imagePickerController(_ picker: UIImagePickerController, didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]) {
            parent.done(info[.originalImage] as? UIImage)
            parent.dismiss()
        }

        func imagePickerControllerDidCancel(_ picker: UIImagePickerController) {
            parent.done(nil)
            parent.dismiss()
        }
    }
}

// MARK: - Attachments

/// Signed, short-lived links to private files. Photos show as thumbnails.
struct StoredFilesView: View {
    let bucket: String
    let files: [StoredFile]
    var onInk = false
    @State private var links: [String: URL] = [:]

    var body: some View {
        if !files.isEmpty {
            VStack(alignment: .leading, spacing: Space.xs) {
                ForEach(files, id: \.path) { f in
                    let url = links[f.path]
                    let isImage = f.type.map { $0.hasPrefix("image/") } ?? (f.name.range(of: "\\.(jpe?g|png|webp|heic)$", options: [.regularExpression, .caseInsensitive]) != nil)
                    if isImage, let url {
                        Button { Browser.open(url) } label: {
                            AsyncImage(url: url) { image in
                                image.resizable().scaledToFill()
                            } placeholder: {
                                Palette.mist
                            }
                            .frame(width: 220, height: 220)
                            .clipShape(RoundedRectangle(cornerRadius: Radius.md, style: .continuous))
                        }
                        .buttonStyle(PressStyle())
                        .accessibilityLabel("Open \(f.name)")
                    } else {
                        Button { if let url { Browser.open(url) } } label: {
                            HStack(spacing: 8) {
                                Image(systemName: "doc.text").font(.system(size: 16)).foregroundStyle(onInk ? Palette.white : Palette.ink)
                                Txt(f.name, .small, color: onInk ? Palette.white : Palette.ink, lines: 1)
                            }
                            .padding(Space.xs)
                            .background(onInk ? Palette.white.opacity(0.12) : Palette.paper, in: RoundedRectangle(cornerRadius: Radius.sm, style: .continuous))
                        }
                        .buttonStyle(PressStyle())
                    }
                }
            }
            .task(id: files.map(\.path).joined(separator: "|")) {
                links = (try? await API.shared.signedURLs(bucket: bucket, paths: files.map(\.path))) ?? links
            }
        }
    }
}

/// Files picked on the phone but not sent yet.
struct PickedFilesView: View {
    let files: [Picked]
    let onRemove: (Picked.ID) -> Void

    var body: some View {
        if !files.isEmpty {
            Flow(spacing: Space.xs) {
                ForEach(files) { f in
                    HStack(spacing: 6) {
                        Image(systemName: f.isImage ? "photo" : "doc").font(.system(size: 14)).foregroundStyle(Palette.blue)
                        Txt(f.name, .small, lines: 1).frame(maxWidth: 160, alignment: .leading)
                        Button { onRemove(f.id) } label: {
                            Image(systemName: "xmark").font(.system(size: 12, weight: .bold)).foregroundStyle(Palette.ink).padding(6)
                        }
                        .accessibilityLabel("Remove \(f.name)")
                    }
                    .padding(.leading, 10)
                    .padding(.trailing, 4)
                    .padding(.vertical, 2)
                    .background(Palette.blueSoft, in: Capsule())
                }
            }
        }
    }
}

// MARK: - Chat

struct ThreadView: View {
    let threadID: String
    @Environment(AuthStore.self) private var auth

    struct Info {
        var kind: String
        var classID: String
        var className: String
        var studentName: String?
        var canPost: Bool
    }

    @State private var info: Info?
    @State private var messages: [Message]?
    @State private var names: [String: String] = [:]
    @State private var text = ""
    @State private var files: [Picked] = []
    @State private var sending = false
    @State private var error: String?
    @State private var source: PickSource?
    @State private var askSource = false

    var body: some View {
        let me = auth.userID
        let title = info.map { $0.kind == "announcements" ? $0.className : $0.studentName ?? auth.tuition?.tutorNames(classID: $0.classID) ?? "Your tutor" } ?? "Messages"
        let subtitle = info.map { $0.kind == "announcements" ? "Announcements" : $0.className }
        VStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 0) {
                Header(title: title)
                if let subtitle { Txt(subtitle, .small, color: Palette.slate).padding(.leading, 52).padding(.top, -Space.xs) }
            }
            .frame(maxWidth: maxContentWidth)
            .padding(.horizontal, Space.lg)
            .padding(.bottom, Space.xs)

            if let messages {
                ScrollViewReader { proxy in
                    ScrollView {
                        LazyVStack(spacing: Space.sm) {
                            Txt(info?.kind == "announcements" ? "Lesson news from your tutor. Only tutors post here." : "Only you and your tutors can see this chat. Ask anything, or send photos of your work.", .small, color: Palette.slate, align: .center)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, Space.md)
                            ForEach(Array(messages.enumerated()), id: \.element.id) { i, m in
                                let mine = m.senderId == me
                                let newDay = i == 0 || Dates.relativeDay(messages[i - 1].createdAt) != Dates.relativeDay(m.createdAt)
                                VStack(spacing: 4) {
                                    if newDay { Txt(Dates.relativeDay(m.createdAt), .caption, color: Palette.slate, align: .center).padding(.vertical, Space.xs) }
                                    HStack {
                                        if mine { Spacer(minLength: 40) }
                                        VStack(alignment: mine ? .trailing : .leading, spacing: 4) {
                                            if !mine { Txt(names[m.senderId ?? ""] ?? "GCSE2MED", .caption, color: Palette.slate) }
                                            VStack(alignment: .leading, spacing: Space.xs) {
                                                if !m.body.isEmpty { Txt(m.body, color: mine ? Palette.white : Palette.ink, selectable: true) }
                                                StoredFilesView(bucket: "chat", files: m.attachments ?? [], onInk: mine)
                                            }
                                            .padding(Space.sm)
                                            .background(mine ? Palette.blue : Palette.card, in: UnevenRoundedRectangle(
                                                topLeadingRadius: Radius.lg, bottomLeadingRadius: mine ? Radius.lg : 6, bottomTrailingRadius: mine ? 6 : Radius.lg, topTrailingRadius: Radius.lg, style: .continuous))
                                            .overlay {
                                                if !mine {
                                                    UnevenRoundedRectangle(topLeadingRadius: Radius.lg, bottomLeadingRadius: 6, bottomTrailingRadius: Radius.lg, topTrailingRadius: Radius.lg, style: .continuous)
                                                        .strokeBorder(Palette.mist, lineWidth: 1)
                                                }
                                            }
                                            Txt(Dates.formatTime(m.createdAt), .caption, color: Palette.slate)
                                        }
                                        if !mine { Spacer(minLength: 40) }
                                    }
                                }
                                .id(m.id)
                            }
                            Color.clear.frame(height: 1).id("bottom")
                        }
                        .frame(maxWidth: maxContentWidth)
                        .frame(maxWidth: .infinity)
                        .padding(.horizontal, Space.lg)
                        .padding(.vertical, Space.sm)
                    }
                    .scrollDismissesKeyboard(.interactively)
                    .defaultScrollAnchor(.bottom)
                    .onChange(of: messages.count) { _, _ in withAnimation { proxy.scrollTo("bottom", anchor: .bottom) } }
                }
            } else {
                LoadingView()
            }

            if let error { Banner(tone: .red, text: error).padding(.horizontal, Space.lg).padding(.bottom, Space.xs) }
            if info?.canPost == true { composer }
        }
        .background(Palette.paper.ignoresSafeArea())
        .toolbar(.hidden, for: .navigationBar)
        .modifier(Pickers(source: $source, limit: 5 - files.count, onPick: { files = Array((files + $0).prefix(5)) }, onError: { error = $0 }))
        .confirmationDialog("Attach", isPresented: $askSource) {
            Button("Take a photo") { source = .camera }
            Button("Choose photos") { source = .photos }
            Button("Choose a file") { source = .files }
            Button("Cancel", role: .cancel) {}
        }
        .task { await loadInfo() }
        .task {
            // New messages: check every 10 seconds while the chat is open.
            while !Task.isCancelled {
                await load()
                try? await Task.sleep(for: .seconds(10))
            }
        }
    }

    private var composer: some View {
        VStack(spacing: Space.xs) {
            PickedFilesView(files: files) { id in files.removeAll { $0.id == id } }
            HStack(alignment: .bottom, spacing: Space.xs) {
                Button { askSource = true } label: {
                    Image(systemName: "paperclip").font(.system(size: 19, weight: .medium)).foregroundStyle(Palette.ink)
                        .frame(width: 46, height: 46)
                        .background(Palette.card, in: Circle())
                        .overlay(Circle().strokeBorder(Palette.mistStrong, lineWidth: 1.5))
                }
                .accessibilityLabel("Attach a photo or file")
                TextField("Message", text: $text, axis: .vertical)
                    .lineLimit(1...6)
                    .font(TextStyle.body.font)
                    .padding(.horizontal, Space.sm)
                    .padding(.vertical, 12)
                    .frame(minHeight: 46)
                    .background(Palette.card, in: RoundedRectangle(cornerRadius: Radius.md, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: Radius.md, style: .continuous).strokeBorder(Palette.mistStrong, lineWidth: 1.5))
                    .onChange(of: text) { _, t in if t.count > 4000 { text = String(t.prefix(4000)) } }
                    .accessibilityLabel("Message")
                Button(action: send) {
                    Group {
                        if sending { ProgressView().tint(Palette.white) } else { Image(systemName: "arrow.up").font(.system(size: 19, weight: .bold)) }
                    }
                    .foregroundStyle(Palette.white)
                    .frame(width: 46, height: 46)
                    .background(Palette.blue, in: Circle())
                }
                .disabled(sending)
                .accessibilityLabel("Send")
            }
        }
        .frame(maxWidth: maxContentWidth)
        .padding(.horizontal, Space.lg)
        .padding(.top, Space.xs)
        .padding(.bottom, Space.sm)
        .frame(maxWidth: .infinity)
        .background(Palette.paper)
        .overlay(alignment: .top) { Rule() }
    }

    private func loadInfo() async {
        struct Row: Decodable { var id: String; var kind: String; var classId: String; var studentId: String?; var classes: ClassName? }
        struct Person: Decodable { var fullName: String?; var username: String? }
        guard let th: Row = try? await API.shared.from("threads").select("id,kind,class_id,student_id,classes(name)").eq("id", threadID).first() else {
            if info == nil && messages?.isEmpty != false { error = "This conversation isn't available." }
            return
        }
        let staff = auth.isStaff
        var studentName: String?
        if let sid = th.studentId, staff, let other: Person = try? await API.shared.from("profiles").select("full_name,username").eq("id", sid).first() {
            studentName = other.fullName ?? other.username
        }
        info = Info(kind: th.kind, classID: th.classId, className: th.classes?.name ?? "Class", studentName: studentName, canPost: th.kind == "direct" || staff)
    }

    private func load() async {
        struct Person: Decodable { var id: String; var fullName: String?; var username: String?; var role: String }
        guard let rows: [Message] = try? await API.shared.from("messages").select("*").eq("thread_id", threadID).isNull("deleted_at").order("created_at", ascending: false).limit(200).fetch() else {
            if messages == nil { messages = [] }
            return
        }
        let ordered = Array(rows.reversed())
        if ordered != messages { messages = ordered }
        let me = auth.userID
        let unknown = Array(Set(rows.compactMap(\.senderId).filter { $0 != me && names[$0] == nil }))
        if !unknown.isEmpty, let people: [Person] = try? await API.shared.from("profiles").select("id,full_name,username,role").in("id", unknown).fetch() {
            for p in people { names[p.id] = (p.fullName ?? p.username ?? "Someone") + (p.role != "student" ? " (tutor)" : "") }
        }
        _ = try? await API.shared.rpcRaw("mark_thread_read", ["p_thread": .string(threadID)])
        await auth.refresh()
    }

    private func send() {
        let body = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !body.isEmpty || !files.isEmpty, let me = auth.userID else { return }
        sending = true
        error = nil
        Task {
            do {
                let attachments = files.isEmpty ? [] : try await Uploads.upload(bucket: "chat", folder: threadID, files: files)
                try await API.shared.from("messages").insert([[
                    "thread_id": .string(threadID), "sender_id": .string(me), "body": .string(body), "attachments": .array(attachments.map(\.json)),
                ]])
                text = ""
                files = []
                await load()
            } catch let e as UploadError where e.message.contains("MB") {
                error = e.message
            } catch {
                self.error = "Message not sent. Check your connection and try again."
            }
            sending = false
        }
    }
}

// MARK: - Handing in work

struct WorkView: View {
    let assignmentID: String
    @Environment(AuthStore.self) private var auth
    @Environment(Router.self) private var router

    @State private var assignment: Assignment?
    @State private var submission: Submission?
    @State private var loaded = false
    @State private var files: [Picked] = []
    @State private var note = ""
    @State private var busy = false
    @State private var msg: (tone: BannerTone, text: String)?
    @State private var source: PickSource?

    var body: some View {
        Group {
            if !loaded {
                LoadingView()
            } else if let a = assignment {
                content(a)
            } else {
                Screen {
                    Header(title: "Work")
                    Banner(tone: .red, text: "This piece of work isn't available any more.")
                }
            }
        }
        .task { await load() }
        .modifier(Pickers(source: $source, limit: 10 - files.count, onPick: { files = Array((files + $0).prefix(10)) }, onError: { msg = (.red, $0) }))
    }

    private func content(_ a: Assignment) -> some View {
        let s = submission
        let marked = s?.marked == true
        let overdue = s == nil && (Dates.parse(a.dueAt) ?? .distantFuture) < Date()
        return Screen {
            Header(title: a.kindName)
            VStack(alignment: .leading, spacing: Space.xs) {
                Txt(a.title, .title)
                Txt([a.classes?.name, a.dueAt.map { "Due \(Dates.formatDay($0)), \(Dates.formatTime($0))" } ?? "No due date", a.maxMark.map { "Out of \(Dates.formatMark($0, nil) ?? "")" }].compactMap { $0 }.joined(separator: " · "), .small, color: Palette.slate)
                Flow(spacing: Space.xs) {
                    if marked { Tag(label: "Marked", tone: .green) } else if s != nil { Tag(label: "Handed in", tone: .blue) } else if overdue { Tag(label: "Overdue", tone: .red) } else { Tag(label: "To do", tone: .amber) }
                    ForEach(a.topics ?? [], id: \.self) { Tag(label: $0) }
                }
            }
            if let instructions = a.instructions { CardBox { Txt(instructions, selectable: true) } }

            if marked, let s {
                CardBox(tone: .highlight) {
                    Txt("YOUR MARK", .caption)
                    Txt(Dates.formatMark(s.mark, a.maxMark) ?? "Marked", .display)
                    if let feedback = s.feedback { Txt(feedback, selectable: true) }
                    let lost = (s.mistakeTypes ?? []).compactMap(MistakeType.init(rawValue:)).map { $0.name.lowercased() }
                    if !lost.isEmpty { Txt("Marks lost to: \(lost.joined(separator: ", "))", .small) }
                }
            }

            if let s {
                CardBox {
                    Txt("What you handed in", .heading)
                    if let at = s.submittedAt { Txt("\(Dates.formatDay(at)), \(Dates.formatTime(at))", .small, color: Palette.slate) }
                    if let n = s.note, !n.isEmpty { Txt(n) }
                    StoredFilesView(bucket: "submissions", files: s.files ?? [])
                }
            }

            if !marked {
                CardBox {
                    Txt(s == nil ? "Your work" : "Add more", .heading)
                    Txt("Photos of written work, PDFs or Word files. Up to 20 MB each.", .small, color: Palette.slate)
                    Flow(spacing: Space.xs) {
                        AppButton("Camera", tone: .secondary, icon: "camera", compact: true) { source = .camera }
                        AppButton("Photos", tone: .secondary, icon: "photo.on.rectangle", compact: true) { source = .photos }
                        AppButton("File", tone: .secondary, icon: "doc", compact: true) { source = .files }
                    }
                    PickedFilesView(files: files) { id in files.removeAll { $0.id == id } }
                    Field(label: "Note for your tutor (optional)", text: $note, placeholder: "e.g. I got stuck on question 4", multiline: true)
                }
            } else {
                AppButton("Ask your tutor about this", tone: .secondary, icon: "bubble.left.and.bubble.right") {
                    Task {
                        if let id = try? await API.shared.rpc("direct_thread", ["p_class": .string(a.classId)], as: String.self) { router.open(.thread(id)) }
                    }
                }
            }
            if let msg { Banner(tone: msg.tone, text: msg.text) }
        } footer: {
            if !marked { AppButton(s == nil ? "Hand in" : "Hand in again", icon: "icloud.and.arrow.up", loading: busy) { handIn(a) } }
        }
    }

    private func load() async {
        guard let uid = auth.userID else { return }
        let api = API.shared
        async let a: Assignment? = try? api.from("assignments").select("*, classes(name)").eq("id", assignmentID).first()
        async let s: Submission? = try? api.from("submissions").select("*").eq("assignment_id", assignmentID).eq("student_id", uid).first()
        assignment = await a
        submission = await s
        loaded = true
    }

    private func handIn(_ a: Assignment) {
        guard !files.isEmpty || !note.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            msg = (.red, "Add a photo or file of your work, or a note for your tutor.")
            return
        }
        guard let uid = auth.userID else { return }
        busy = true
        msg = nil
        Task {
            do {
                let stored = files.isEmpty ? [] : try await Uploads.upload(bucket: "submissions", folder: "\(uid)/\(a.id)", files: files)
                let keep = submission.map { $0.marked ? [] : ($0.files ?? []) } ?? []
                let trimmed = note.trimmingCharacters(in: .whitespacesAndNewlines)
                try await API.shared.rpcRaw("submit_work", [
                    "p_assignment": .string(a.id), "p_note": trimmed.isEmpty ? .null : .string(trimmed), "p_files": .array((keep + stored).map(\.json)),
                ])
                files = []
                note = ""
                msg = (.green, "Handed in. Your tutor gets a notification.")
                await load()
                await auth.refresh()
            } catch let e as UploadError where e.message.contains("MB") {
                msg = (.red, e.message)
            } catch {
                msg = (.red, "Couldn't hand in. Check your connection and try again.")
            }
            busy = false
        }
    }
}
