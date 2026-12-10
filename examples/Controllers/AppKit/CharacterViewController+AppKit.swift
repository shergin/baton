#if canImport(AppKit)
import AppKit
import Baton
import Observation

/// A character's detail, driven by a handle without SwiftUI. The controller
/// holds the handle and the retention that keeps its records alive, renders
/// once when its view loads, and again whenever anything it rendered changes.
@MainActor
public final class CharacterViewController: NSViewController {
    private let handle: OperationHandle<CharacterQuery>
    private var retention: Retention?

    public let nameLabel = NSTextField(labelWithString: "")
    public let detailsLabel = NSTextField(labelWithString: "")
    public let originLabel = NSTextField(labelWithString: "")
    public let errorLabel = NSTextField(wrappingLabelWithString: "")
    private let spinner = NSProgressIndicator()
    private let retryButton = NSButton(title: "Retry", target: nil, action: nil)

    public init(environment: Environment, id: String) {
        handle = environment.handle(for: CharacterQuery(id: id))
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    public override func loadView() {
        nameLabel.font = .preferredFont(forTextStyle: .largeTitle)
        detailsLabel.textColor = .secondaryLabelColor
        errorLabel.textColor = .systemRed
        spinner.style = .spinning
        retryButton.target = self
        retryButton.action = #selector(retry)
        let stack = NSStackView(views: [spinner, nameLabel, detailsLabel, originLabel, errorLabel, retryButton])
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.edgeInsets = NSEdgeInsets(top: 20, left: 20, bottom: 20, right: 20)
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
            CharacterContent(handle.phase)
        } onChange: { [weak self] in
            Task { @MainActor in self?.observe() }
        }
        render(content)
    }

    private func render(_ content: CharacterContent) {
        switch content {
        case .loading:
            show(loading: true, name: "", details: "", origin: "", error: nil)
        case .failed(let message):
            show(loading: false, name: "", details: "", origin: "", error: message)
        case .ready(let name, let details, let origin):
            show(loading: false, name: name, details: details, origin: "Origin: \(origin)", error: nil)
        }
    }

    private func show(loading: Bool, name: String, details: String, origin: String, error: String?) {
        spinner.isHidden = !loading
        if loading { spinner.startAnimation(nil) } else { spinner.stopAnimation(nil) }
        nameLabel.stringValue = name
        detailsLabel.stringValue = details
        originLabel.stringValue = origin
        errorLabel.stringValue = error ?? ""
        errorLabel.isHidden = error == nil
        retryButton.isHidden = error == nil
    }

    @objc private func retry() {
        handle.retry()
    }
}
#endif
