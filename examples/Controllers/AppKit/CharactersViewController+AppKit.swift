#if canImport(AppKit)
import AppKit
import Baton
import Observation

/// A page of characters in a table. The controller watches only which rows
/// there are; each cell watches the fields it shows, so a commit that renames
/// one character renders one cell and reloads nothing.
@MainActor
public final class CharactersViewController: NSViewController, NSTableViewDataSource, NSTableViewDelegate {
    /// Called with the id of the character the user selects.
    public var selected: (String) -> Void = { _ in }

    private let handle: OperationHandle<CharactersQuery>
    private var retention: Retention?
    private var rows: [CharactersContent.Row] = []

    public let tableView = NSTableView()
    public let errorLabel = NSTextField(wrappingLabelWithString: "")

    public init(environment: Environment, page: Int = 1) {
        handle = environment.handle(for: CharactersQuery(page: page))
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    public override func loadView() {
        tableView.addTableColumn(NSTableColumn(identifier: CharacterCell.identifier))
        tableView.headerView = nil
        tableView.rowHeight = 44
        tableView.dataSource = self
        tableView.delegate = self
        let scrollView = NSScrollView()
        scrollView.documentView = tableView
        scrollView.hasVerticalScroller = true
        errorLabel.textColor = .systemRed
        errorLabel.isHidden = true
        let stack = NSStackView(views: [errorLabel, scrollView])
        stack.orientation = .vertical
        view = stack
    }

    public override func viewDidLoad() {
        super.viewDidLoad()
        retention = handle.retain()
        observe()
    }

    /// Renders what the content reads, and registers for the next change
    /// to any of it. The first change calls the handler, which renders and
    /// registers again in the next main-actor turn, after the commit that
    /// made the change has ended.
    private func observe() {
        let content = withObservationTracking {
            CharactersContent(handle.phase)
        } onChange: { [weak self] in
            Task { @MainActor in self?.observe() }
        }
        render(content)
    }

    private func render(_ content: CharactersContent) {
        switch content {
        case .loading:
            rows = []
            errorLabel.isHidden = true
        case .failed(let message):
            rows = []
            errorLabel.stringValue = message
            errorLabel.isHidden = false
        case .ready(let ready):
            rows = ready
            errorLabel.isHidden = true
        }
        tableView.reloadData()
    }

    public func numberOfRows(in tableView: NSTableView) -> Int {
        rows.count
    }

    public func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        let cell = tableView.makeView(withIdentifier: CharacterCell.identifier, owner: nil) as? CharacterCell ?? CharacterCell()
        cell.bind(rows[row].character)
        return cell
    }

    public func tableViewSelectionDidChange(_ notification: Notification) {
        guard rows.indices.contains(tableView.selectedRow) else { return }
        selected(rows[tableView.selectedRow].id)
    }
}

/// A row of the table. It takes a lens, not a model: the fragment's
/// generated struct, handed down by the controller as a parent view hands
/// it to a child.
@MainActor
public final class CharacterCell: NSTableCellView {
    static let identifier = NSUserInterfaceItemIdentifier("CharacterCell")

    /// Which binding a registration belongs to: a change to a row the cell
    /// has left finds a newer binding and registers nothing.
    private var binding = 0
    public let nameLabel = NSTextField(labelWithString: "")
    public let detailsLabel = NSTextField(labelWithString: "")

    public init() {
        super.init(frame: .zero)
        identifier = Self.identifier
        detailsLabel.textColor = .secondaryLabelColor
        let stack = NSStackView(views: [nameLabel, detailsLabel])
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 2
        stack.translatesAutoresizingMaskIntoConstraints = false
        addSubview(stack)
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 8),
            stack.centerYAnchor.constraint(equalTo: centerYAnchor),
        ])
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    public func bind(_ character: CharacterCell_character) {
        binding += 1
        observe(character, binding: binding)
    }

    /// A recycled cell stops following the row it left before it is bound
    /// to the next one.
    public override func prepareForReuse() {
        super.prepareForReuse()
        binding += 1
    }

    /// Renders what the content reads, and registers for the next change
    /// to any of it, while the cell is bound to the same row.
    private func observe(_ character: CharacterCell_character, binding: Int) {
        guard binding == self.binding else { return }
        let content = withObservationTracking {
            CharacterCellContent(character)
        } onChange: { [weak self] in
            Task { @MainActor in self?.observe(character, binding: binding) }
        }
        render(content)
    }

    private func render(_ content: CharacterCellContent) {
        nameLabel.stringValue = content.name
        detailsLabel.stringValue = content.details
    }
}
#endif
