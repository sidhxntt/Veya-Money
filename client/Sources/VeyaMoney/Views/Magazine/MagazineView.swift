import SwiftUI

/// The Money Edit: the week's issue as a magazine you swipe through, on Ember's black. The cover (the week, the cover
/// line and what's inside), a page per story, and a last page with every source. Opened from the newspaper at the top
/// of Profile, which shows once an issue is kept on the iPhone (`MoneyMagazine`), so it never waits for anything.
struct MagazineView: View {
    @Environment(AppStore.self) private var store
    private var magazine = MoneyMagazine.shared
    @State private var page = 0
    /// Fixed when it opens: pages mustn't move while you read.
    @State private var order: [Int] = []

    var body: some View {
        VStack(spacing: 0) {
            topBar
            if let issue = magazine.issue, order.count == issue.stories.count {
                TabView(selection: $page) {
                    cover(issue).tag(0)
                    ForEach(Array(order.enumerated()), id: \.element) { position, index in
                        storyPage(issue, index: index).tag(position + 1)
                    }
                    sources(issue).tag(issue.stories.count + 1)
                }
                .tabViewStyle(.page(indexDisplayMode: .never))
                .sensoryFeedback(.selection, trigger: page)
            } else {
                empty
            }
        }
        .foregroundStyle(.white)
        .emberScreen("")
        .toolbar(.hidden, for: .navigationBar)
        .onAppear {
            settle()
            magazine.markRead()
        }
        // A newer issue came in while this was open: back to its cover.
        .onChange(of: magazine.issue) {
            page = 0
            settle()
            magazine.markRead()
        }
    }

    private func settle() {
        guard let issue = magazine.issue else { return }
        order = store.magazineOrder(issue)
    }

    private var topBar: some View {
        HStack {
            Button { store.pop() } label: {
                Image(systemName: "chevron.left")
                    .font(.system(size: 17, weight: .semibold))
                    .frame(width: 44, height: 44)
                    .background(TillGlass(shape: Circle()))
            }
            .buttonStyle(EmberPress(scale: 0.9))
            .accessibilityLabel("Back")
            Spacer()
            if let issue = magazine.issue {
                Text("\(page + 1) of \(issue.stories.count + 2)")
                    .font(.ember(13.5, .semibold))
                    .monospacedDigit()
                    .foregroundStyle(Ember.dim)
                    .contentTransition(.numericText())
                    .animation(.snappy, value: page)
                    .accessibilityLabel("Page \(page + 1) of \(issue.stories.count + 2)")
            }
        }
        .padding(.horizontal, 16)
        .padding(.top, 4)
        .padding(.bottom, 8)
    }

    // MARK: Cover

    private func cover(_ issue: MoneyIssue) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                MagazineArt(kind: issue.stories[0].kind, height: 372) {
                    VStack(alignment: .leading, spacing: 0) {
                        Text("The Money Edit")
                            .font(.ember(40, .bold))
                            .tracking(-1.4)
                            .minimumScaleFactor(0.7)
                            .lineLimit(1)
                        Text("\(issue.weekLine) · India")
                            .font(.ember(14, .semibold))
                            .opacity(0.8)
                            .padding(.top, 4)
                        Spacer(minLength: 20)
                        Text(issue.title)
                            .font(.ember(29, .bold))
                            .tracking(-0.7)
                            .fixedSize(horizontal: false, vertical: true)
                        Text(issue.stories[0].dek)
                            .font(.ember(15.5))
                            .opacity(0.88)
                            .lineSpacing(2)
                            .lineLimit(4)
                            .padding(.top, 8)
                    }
                }
                .accessibilityElement(children: .combine)
                .accessibilityAddTraits(.isHeader)

                Text("In this issue")
                    .font(.ember(13.5))
                    .foregroundStyle(Ember.dim)
                    .padding(.top, 26)
                    .padding(.leading, 4)
                VStack(spacing: 0) {
                    ForEach(Array(order.enumerated()), id: \.element) { position, index in
                        contentsRow(issue.stories[index], page: position + 1)
                        if position < order.count - 1 { RowDivider() }
                    }
                }
                .padding(.horizontal, 18)
                .background(RoundedRectangle(cornerRadius: 26, style: .continuous).fill(Ember.tile))
                .padding(.top, 8)
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 40)
        }
        .scrollIndicators(.hidden)
    }

    private func contentsRow(_ story: MoneyIssue.Story, page target: Int) -> some View {
        Button {
            Ember.Sound.row()
            withAnimation(.snappy) { page = target }
        } label: {
            HStack(alignment: .top, spacing: 12) {
                Circle()
                    .fill(MagazineArt<EmptyView>.tone(story.kind))
                    .frame(width: 8, height: 8)
                    .padding(.top, 5)
                VStack(alignment: .leading, spacing: 4) {
                    Text("\(story.kindTitle) · \(story.kicker)")
                        .font(.ember(12.5))
                        .foregroundStyle(Ember.dim)
                    Text(story.headline)
                        .font(.ember(16, .semibold))
                        .tracking(-0.2)
                        .foregroundStyle(.white)
                        .multilineTextAlignment(.leading)
                        .fixedSize(horizontal: false, vertical: true)
                    if let reason = store.magazineReason(story) { forYou(reason) }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                Image(systemName: "chevron.right")
                    .font(.system(size: 12, weight: .bold))
                    .foregroundStyle(Ember.note)
                    .padding(.top, 4)
            }
            .padding(.vertical, 15)
            .contentShape(Rectangle())
        }
        .buttonStyle(EmberPress(scale: 0.98))
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
    }

    /// "For you · ₹4,200 on food this month".
    private func forYou(_ reason: String) -> some View {
        Text("For you · \(reason)")
            .font(.ember(12.5, .semibold))
            .foregroundStyle(Ember.accent)
            .multilineTextAlignment(.leading)
            .fixedSize(horizontal: false, vertical: true)
    }

    // MARK: A story

    private func storyPage(_ issue: MoneyIssue, index: Int) -> some View {
        let story = issue.stories[index]
        return ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                MagazineArt(kind: story.kind, height: 250) {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("\(story.kindTitle) · \(story.kicker)")
                            .font(.ember(13, .semibold))
                            .opacity(0.8)
                        Spacer(minLength: 24)
                        Text(story.headline)
                            .font(.ember(28, .bold))
                            .tracking(-0.7)
                            .fixedSize(horizontal: false, vertical: true)
                            .accessibilityAddTraits(.isHeader)
                    }
                }
                VStack(alignment: .leading, spacing: 0) {
                    if let reason = store.magazineReason(story) {
                        forYou(reason)
                            .padding(.bottom, 10)
                    }
                    Text(story.dek)
                        .font(.ember(18, .semibold))
                        .tracking(-0.25)
                        .lineSpacing(3)
                        .fixedSize(horizontal: false, vertical: true)
                    ForEach(Array(story.body.enumerated()), id: \.offset) { _, paragraph in
                        Text(paragraph)
                            .font(.ember(16, .regular))
                            .foregroundStyle(.white.opacity(0.82))
                            .lineSpacing(5)
                            .fixedSize(horizontal: false, vertical: true)
                            .padding(.top, 14)
                    }
                }
                .textSelection(.enabled)
                .padding(.horizontal, 4)
                .padding(.top, 20)

                VStack(alignment: .leading, spacing: 5) {
                    Text("Try this")
                        .font(.ember(12.5, .semibold))
                        .foregroundStyle(Ember.dim)
                    Text(story.takeaway)
                        .font(.ember(16, .semibold))
                        .lineSpacing(3)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(18)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(RoundedRectangle(cornerRadius: 22, style: .continuous).fill(Ember.tile))
                .padding(.top, 24)

                Button {
                    Blip.shared.play([.init(f: 520, to: 880, d: 0.05, g: 0.04)])
                    store.push(.askWren(issue.topic(index)))
                } label: {
                    HStack(spacing: 10) {
                        WrenMark(side: 24)
                        Text("Ask Wren what this means for me")
                    }
                    .font(.ember(16, .semibold))
                    .foregroundStyle(.black)
                    .frame(maxWidth: .infinity)
                    .frame(height: 54)
                    .background(Capsule().fill(.white))
                }
                .buttonStyle(EmberPress(scale: 0.97))
                .padding(.top, 14)

                sourceLine(story.source)
                    .padding(.horizontal, 4)
                    .padding(.top, 18)
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 40)
        }
        .scrollIndicators(.hidden)
    }

    private func sourceLine(_ source: MoneyIssue.Source) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text("Source: \(source.name)\(source.publishedLine.map { " · \($0)" } ?? "")")
                .font(.ember(13))
                .foregroundStyle(Ember.dim)
            if let link = source.link {
                Link(destination: link) {
                    HStack(spacing: 5) {
                        Text("Read the source")
                        Image(systemName: "arrow.up.right").font(.system(size: 11, weight: .bold))
                    }
                    .font(.ember(13.5, .semibold))
                    .foregroundStyle(Ember.accent)
                    .frame(minHeight: 44)
                    .contentShape(Rectangle())
                }
                .accessibilityLabel("Read the source, \(source.name)")
            }
        }
    }

    // MARK: The last page

    private func sources(_ issue: MoneyIssue) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                Text("Where it comes from")
                    .font(.ember(28, .bold))
                    .tracking(-0.7)
                    .accessibilityAddTraits(.isHeader)
                Text("Written with AI by Veya Money for the \(issue.weekLine.prefix(1).lowercased() + issue.weekLine.dropFirst()), only about India, from its regulators, official statistics and Indian news sites. Every story names its page. Which stories are for you is worked out on this iPhone.")
                    .font(.ember(15.5))
                    .foregroundStyle(.white.opacity(0.75))
                    .lineSpacing(3)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, 10)
                VStack(spacing: 0) {
                    ForEach(Array(issue.stories.enumerated()), id: \.offset) { index, story in
                        VStack(alignment: .leading, spacing: 4) {
                            Text(story.headline)
                                .font(.ember(15.5, .semibold))
                                .fixedSize(horizontal: false, vertical: true)
                            sourceLine(story.source)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.top, 14)
                        .padding(.bottom, 4)
                        if index < issue.stories.count - 1 { RowDivider() }
                    }
                }
                .padding(.horizontal, 18)
                .background(RoundedRectangle(cornerRadius: 26, style: .continuous).fill(Ember.tile))
                .padding(.top, 20)
                Text("General information, not financial advice. Before you invest, talk to a SEBI-registered adviser.")
                    .font(.ember(13))
                    .foregroundStyle(Ember.dim)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, 16)
            }
            .padding(.horizontal, 16)
            .padding(.top, 8)
            .padding(.bottom, 40)
        }
        .scrollIndicators(.hidden)
    }

    /// Not normally seen: Profile shows the newspaper only once an issue is here.
    private var empty: some View {
        VStack(spacing: 8) {
            Text("Your first issue is on its way")
                .font(.ember(20, .semibold))
            Text("It arrives by itself, once a week.")
                .font(.ember(15))
                .foregroundStyle(Ember.dim)
        }
        .multilineTextAlignment(.center)
        .padding(.horizontal, 32)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

/// A story's picture: its kind's colour as Ember's glow, coming up from the bottom corner under the grain.
/// Blue for spending, green for saving and investing, amber for a fact.
struct MagazineArt<Content: View>: View {
    var kind: String
    var height: CGFloat
    @ViewBuilder var content: Content

    static func tone(_ kind: String) -> Color {
        switch kind {
        case "investing": return Color(hex: 0x1FA971)
        case "fact": return Color(hex: 0xD9822B)
        default: return Ember.toneColor
        }
    }

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 34, style: .continuous)
        content
            .foregroundStyle(.white)
            .padding(22)
            .frame(maxWidth: .infinity, minHeight: height, alignment: .topLeading)
            .background {
                ZStack {
                    Color(hex: 0x0E0F12)
                    EllipticalGradient(colors: [Self.tone(kind), Self.tone(kind).opacity(0.55), .clear],
                                       center: UnitPoint(x: 0.9, y: 0.05), startRadiusFraction: 0, endRadiusFraction: 0.95)
                    // Darker where the words sit, so they always read.
                    LinearGradient(colors: [.clear, .black.opacity(0.5)], startPoint: .center, endPoint: .bottom)
                    EmberGrain.image
                        .resizable(resizingMode: .tile)
                        .blendMode(.overlay)
                        .opacity(0.35)
                }
                .accessibilityHidden(true)
            }
            .clipShape(shape)
            .overlay(shape.strokeBorder(.white.opacity(0.08), lineWidth: 0.5))
    }
}
