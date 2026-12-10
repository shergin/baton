#if canImport(UIKit)
import Baton
import Observation
import UIKit

/// A page of characters in a table. The controller watches only which rows
/// there are; each cell watches the fields it shows, so a commit that renames
/// one character renders one cell and reloads nothing.
@MainActor
public final class CharactersViewController: UITableViewController {
    /// Called with the id of the character the user selects.
    public var selected: (String) -> Void = { _ in }

    private let handle: OperationHandle<CharactersQuery>
    private var retention: Retention?
    private var rows: [CharactersContent.Row] = []

    public init(environment: Environment, page: Int = 1) {
        handle = environment.handle(for: CharactersQuery(page: page))
        super.init(style: .plain)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    public override func viewDidLoad() {
        super.viewDidLoad()
        tableView.register(CharacterCell.self, forCellReuseIdentifier: CharacterCell.identifier)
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
            contentUnavailableConfiguration = UIContentUnavailableConfiguration.loading()
        case .failed(let message):
            rows = []
            var configuration = UIContentUnavailableConfiguration.empty()
            configuration.text = "Could not load"
            configuration.secondaryText = message
            var retry = UIButton.Configuration.bordered()
            retry.title = "Retry"
            configuration.button = retry
            configuration.buttonProperties.primaryAction = UIAction { [weak self] _ in self?.handle.retry() }
            contentUnavailableConfiguration = configuration
        case .ready(let ready):
            rows = ready
            contentUnavailableConfiguration = nil
        }
        tableView.reloadData()
    }

    public override func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        rows.count
    }

    public override func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let cell = tableView.dequeueReusableCell(withIdentifier: CharacterCell.identifier, for: indexPath)
        (cell as? CharacterCell)?.bind(rows[indexPath.row].character)
        return cell
    }

    public override func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        selected(rows[indexPath.row].id)
    }
}

/// A row of the table. It takes a lens, not a model: the fragment's
/// generated struct, handed down by the controller as a parent view hands
/// it to a child.
@MainActor
public final class CharacterCell: UITableViewCell {
    static let identifier = "CharacterCell"

    /// Which binding a registration belongs to: a change to a row the cell
    /// has left finds a newer binding and registers nothing.
    private var binding = 0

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
        var configuration = defaultContentConfiguration()
        configuration.text = content.name
        configuration.secondaryText = content.details
        configuration.secondaryTextProperties.color = .secondaryLabel
        contentConfiguration = configuration
    }
}
#endif
