import Foundation

struct NoteItem: Identifiable, Equatable {
    var id: UUID
    var collection: String
    var title: String
    var body: String
    var updatedAt: Date
}

struct TaskItem: Identifiable, Equatable {
    var id: UUID
    var collection: String
    var title: String
    var notes: String
    var isDone: Bool
    var dueAt: Date?
    var createdAt: Date
}

@MainActor
final class ProductivityStore: ObservableObject {
    @Published private(set) var notes: [NoteItem] = []
    @Published private(set) var tasks: [TaskItem] = []
    @Published private(set) var storageError: String?

    private let database: SQLiteDatabase?

    init(database: SQLiteDatabase?) {
        self.database = database
        reload()
    }

    var noteCollections: [String] {
        Array(Set(notes.map(\.collection))).sorted()
    }

    var taskCollections: [String] {
        Array(Set(tasks.map(\.collection))).sorted()
    }

    var openTaskCount: Int { tasks.filter { !$0.isDone }.count }

    func reload() {
        guard let database else {
            storageError = "Local database is unavailable."
            return
        }
        do {
            notes = try database.rows("SELECT id, collection, title, body, updated_at FROM notes ORDER BY updated_at DESC")
                .compactMap { row in
                    guard let rawID = row.string("id"), let id = UUID(uuidString: rawID),
                          let updated = row.date("updated_at") else { return nil }
                    return NoteItem(
                        id: id,
                        collection: row.string("collection") ?? "Notes",
                        title: row.string("title") ?? "",
                        body: row.string("body") ?? "",
                        updatedAt: updated
                    )
                }
            tasks = try database.rows("SELECT id, collection, title, notes, is_done, due_at, created_at FROM tasks ORDER BY is_done, COALESCE(due_at, created_at) ASC")
                .compactMap { row in
                    guard let rawID = row.string("id"), let id = UUID(uuidString: rawID),
                          let created = row.date("created_at") else { return nil }
                    return TaskItem(
                        id: id,
                        collection: row.string("collection") ?? "Tasks",
                        title: row.string("title") ?? "",
                        notes: row.string("notes") ?? "",
                        isDone: (row.int("is_done") ?? 0) != 0,
                        dueAt: row.date("due_at"),
                        createdAt: created
                    )
                }
            storageError = nil
        } catch {
            storageError = error.localizedDescription
            AppLog.shared.error("Productivity reload failed: \(error.localizedDescription)")
        }
    }

    @discardableResult
    func addNote(title: String, body: String, collection: String) -> NoteItem? {
        let note = NoteItem(
            id: UUID(),
            collection: collection.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "Notes" : collection,
            title: title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "Untitled Note" : title,
            body: body,
            updatedAt: Date()
        )
        do {
            try database?.execute(
                "INSERT INTO notes (id, collection, title, body, updated_at) VALUES (?, ?, ?, ?, ?)",
                bindings: [.text(note.id.uuidString), .text(note.collection), .text(note.title), .text(note.body), .real(note.updatedAt.timeIntervalSince1970)]
            )
            notes.insert(note, at: 0)
            storageError = nil
            return note
        } catch {
            storageError = error.localizedDescription
            return nil
        }
    }

    func updateNote(_ note: NoteItem) {
        var updated = note
        updated.updatedAt = Date()
        if updated.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            updated.title = "Untitled Note"
        }
        do {
            try database?.execute(
                "UPDATE notes SET collection=?, title=?, body=?, updated_at=? WHERE id=?",
                bindings: [.text(updated.collection), .text(updated.title), .text(updated.body), .real(updated.updatedAt.timeIntervalSince1970), .text(updated.id.uuidString)]
            )
            if let index = notes.firstIndex(where: { $0.id == updated.id }) { notes[index] = updated }
            notes.sort { $0.updatedAt > $1.updatedAt }
        } catch {
            storageError = error.localizedDescription
        }
    }

    func deleteNote(id: UUID) {
        do {
            try database?.execute("DELETE FROM notes WHERE id=?", bindings: [.text(id.uuidString)])
            notes.removeAll { $0.id == id }
        } catch {
            storageError = error.localizedDescription
        }
    }

    @discardableResult
    func addTask(title: String, collection: String, dueAt: Date? = nil) -> TaskItem? {
        let cleaned = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleaned.isEmpty else { return nil }
        let task = TaskItem(
            id: UUID(),
            collection: collection.isEmpty ? "Tasks" : collection,
            title: cleaned,
            notes: "",
            isDone: false,
            dueAt: dueAt,
            createdAt: Date()
        )
        do {
            try database?.execute(
                "INSERT INTO tasks (id, collection, title, notes, is_done, due_at, created_at) VALUES (?, ?, ?, ?, 0, ?, ?)",
                bindings: [
                    .text(task.id.uuidString), .text(task.collection), .text(task.title), .text(task.notes),
                    task.dueAt.map { .real($0.timeIntervalSince1970) } ?? .null,
                    .real(task.createdAt.timeIntervalSince1970)
                ]
            )
            tasks.append(task)
            sortTasks()
            storageError = nil
            return task
        } catch {
            storageError = error.localizedDescription
            return nil
        }
    }

    func toggleTask(id: UUID) {
        guard let index = tasks.firstIndex(where: { $0.id == id }) else { return }
        let newValue = !tasks[index].isDone
        do {
            try database?.execute("UPDATE tasks SET is_done=? WHERE id=?", bindings: [.integer(newValue ? 1 : 0), .text(id.uuidString)])
            tasks[index].isDone = newValue
            sortTasks()
        } catch {
            storageError = error.localizedDescription
        }
    }

    func updateTask(_ task: TaskItem) {
        do {
            try database?.execute(
                "UPDATE tasks SET collection=?, title=?, notes=?, due_at=? WHERE id=?",
                bindings: [
                    .text(task.collection), .text(task.title), .text(task.notes),
                    task.dueAt.map { .real($0.timeIntervalSince1970) } ?? .null,
                    .text(task.id.uuidString)
                ]
            )
            if let index = tasks.firstIndex(where: { $0.id == task.id }) { tasks[index] = task }
            sortTasks()
        } catch {
            storageError = error.localizedDescription
        }
    }

    func deleteTask(id: UUID) {
        do {
            try database?.execute("DELETE FROM tasks WHERE id=?", bindings: [.text(id.uuidString)])
            tasks.removeAll { $0.id == id }
        } catch {
            storageError = error.localizedDescription
        }
    }

    private func sortTasks() {
        tasks.sort {
            if $0.isDone != $1.isDone { return !$0.isDone }
            return ($0.dueAt ?? $0.createdAt) < ($1.dueAt ?? $1.createdAt)
        }
    }
}
