import SwiftUI

// MARK: - Glass icon controls

/// Circular Liquid Glass icon label used by top-bar controls.
struct CircleIconLabel: View {
    let systemName: String
    var size: CGFloat = 46
    var isActive: Bool = false
    var rotation: Angle = .zero

    var body: some View {
        Image(systemName: systemName)
            .font(.system(size: 17, weight: .semibold))
            .foregroundStyle(isActive ? Theme.accent : Color.primary)
            .rotationEffect(rotation)
            .frame(width: size, height: size)
            .glassEffect(
                Glass.adaptive(interactive: true, tint: isActive ? Theme.accent.opacity(0.35) : nil),
                in: Circle()
            )
            .contentShape(Circle())
    }
}

/// 46pt Liquid Glass circular button used for back, sort and ellipsis actions.
struct CircleIconButton: View {
    let systemName: String
    var size: CGFloat = 46
    var accessibilityLabel: String? = nil
    var rotation: Angle = .zero
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            CircleIconLabel(systemName: systemName, size: size, rotation: rotation)
        }
        .buttonStyle(TapOnlyButtonStyle())
        .accessibilityLabel(accessibilityLabel ?? systemName)
    }
}

/// Visual for icons hosted inside a shared glass `CapsuleActionBar`.
struct BarIconLabel: View {
    let systemName: String
    var isActive: Bool = false

    var body: some View {
        Image(systemName: systemName)
            .font(.system(size: 18, weight: .semibold))
            .foregroundStyle(isActive ? Theme.accent : Color.primary)
            .frame(width: 44, height: 46)
            .contentShape(Rectangle())
    }
}

struct BarIconButton: View {
    let systemName: String
    var isActive: Bool = false
    var accessibilityLabel: String? = nil
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            BarIconLabel(systemName: systemName, isActive: isActive)
        }
        .buttonStyle(TapOnlyButtonStyle())
        .accessibilityLabel(accessibilityLabel ?? systemName)
    }
}

/// Minimal outline checkbox used in selection mode across song rows and grids.
struct SelectionCheckbox: View {
    let isSelected: Bool
    var isEnabled: Bool = true
    var size: CGFloat = 20
    var overArtwork: Bool = false

    private var tint: Color {
        if overArtwork {
            return Color.white.opacity(0.86)
        }
        if isSelected {
            return Theme.checkboxBorder
        }
        return isEnabled ? Theme.secondaryText.opacity(0.72) : Theme.tertiaryText
    }

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: size * 0.15, style: .continuous)
                .strokeBorder(tint, lineWidth: 1.35)
                .frame(width: size, height: size)
            if isSelected {
                Image(systemName: "checkmark")
                    .font(.system(size: size * 0.5, weight: .bold))
                    .foregroundStyle(tint)
            }
        }
        .frame(width: size, height: size)
        .shadow(
            color: overArtwork ? Color.black.opacity(0.55) : .clear,
            radius: 2, x: 0, y: 1
        )
    }
}

/// Pill-shaped Liquid Glass container for one or more top-bar icons.
struct CapsuleActionBar<Content: View>: View {
    private let content: Content

    init(@ViewBuilder content: () -> Content) {
        self.content = content()
    }

    var body: some View {
        HStack(spacing: 0) {
            content
        }
        .frame(height: 46)
        .padding(.horizontal, 4)
        .glassEffect(.regular, in: Capsule())
    }
}

// MARK: - Top bar & headings

/// Custom top bar: circular glass back button on the left, page-specific controls on the right.
struct ScreenTopBar<Trailing: View>: View {
    var onBack: (() -> Void)?
    var leadingSystemName: String?
    var leadingAccessibilityLabel: String?
    var leadingRotation: Angle = .zero
    var onLeading: (() -> Void)?
    var title: String?
    var showsCompactTitle: Bool
    private let trailing: Trailing

    init(
        onBack: (() -> Void)? = nil,
        leadingSystemName: String? = nil,
        leadingAccessibilityLabel: String? = nil,
        leadingRotation: Angle = .zero,
        onLeading: (() -> Void)? = nil,
        title: String? = nil,
        showsCompactTitle: Bool = false,
        @ViewBuilder trailing: () -> Trailing
    ) {
        self.onBack = onBack
        self.leadingSystemName = leadingSystemName
        self.leadingAccessibilityLabel = leadingAccessibilityLabel
        self.leadingRotation = leadingRotation
        self.onLeading = onLeading
        self.title = title
        self.showsCompactTitle = showsCompactTitle
        self.trailing = trailing()
    }

    var body: some View {
        ZStack {
            GlassEffectContainer(spacing: 12) {
                HStack(spacing: 12) {
                    if let onBack {
                        CircleIconButton(systemName: "chevron.left", accessibilityLabel: "Back", action: onBack)
                    } else if let leadingSystemName, let onLeading {
                        CircleIconButton(
                            systemName: leadingSystemName,
                            accessibilityLabel: leadingAccessibilityLabel ?? leadingSystemName,
                            rotation: leadingRotation,
                            action: onLeading
                        )
                    }
                    Spacer(minLength: 8)
                    trailing
                }
            }

            if let title, showsCompactTitle {
                Text(title)
                    .font(Theme.font(17, weight: .semibold))
                    .foregroundStyle(.primary)
                    .lineLimit(1)
                    .truncationMode(.tail)
                    .padding(.horizontal, 82)
                    .transition(.opacity)
            }
        }
        .frame(minHeight: 46)
        .padding(.horizontal, Theme.horizontalPadding)
        .padding(.top, 6)
        .padding(.bottom, 10)
        .animation(.easeInOut(duration: 0.18), value: showsCompactTitle)
    }
}

extension ScreenTopBar where Trailing == EmptyView {
    init(onBack: (() -> Void)? = nil, title: String? = nil, showsCompactTitle: Bool = false) {
        self.init(onBack: onBack, title: title, showsCompactTitle: showsCompactTitle, trailing: { EmptyView() })
    }
}

struct ScreenTitle: View {
    let text: String

    var body: some View {
        Text(text)
            .font(Theme.font(36, weight: .bold))
            .foregroundStyle(.primary)
            .lineLimit(1)
            .minimumScaleFactor(0.75)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, Theme.horizontalPadding)
            .padding(.top, 14)
            .padding(.bottom, 14)
            .accessibilityAddTraits(.isHeader)
    }
}

struct SectionHeader: View {
    let title: String
    var actionTitle: String? = nil
    var action: (() -> Void)? = nil

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Text(title)
                .font(Theme.font(22, weight: .bold))
                .foregroundStyle(.primary)
                .accessibilityAddTraits(.isHeader)
            Spacer(minLength: 8)
            if let actionTitle, let action {
                Button(action: action) {
                    Text(actionTitle)
                        .font(Theme.font(15, weight: .semibold))
                        .foregroundStyle(Theme.accent)
                }
                .buttonStyle(TapOnlyButtonStyle())
            }
        }
        .padding(.horizontal, Theme.horizontalPadding)
    }
}

// MARK: - Form controls

/// Reference-style search bar: 40pt tall capsule with #1C1C1E-style system fill
/// (adapts automatically for dark/light mode).
struct SearchField: View {
    @Binding var text: String
    let placeholder: String
    var onSubmit: (() -> Void)? = nil
    var focusBinding: FocusState<Bool>.Binding? = nil

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 18, weight: .semibold))
                .foregroundStyle(Theme.secondaryText)

            focusedField

            if !text.isEmpty {
                Button {
                    text = ""
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 17))
                        .foregroundStyle(Theme.tertiaryText)
                }
                .buttonStyle(TapOnlyButtonStyle())
                .accessibilityLabel("Clear search")
            }
        }
        .padding(.horizontal, 16)
        .frame(height: 40)
        .background {
            Capsule().fill(Color(uiColor: .secondarySystemBackground))
        }
        .padding(.horizontal, Theme.horizontalPadding)
    }

    @ViewBuilder
    private var focusedField: some View {
        let field = TextField("", text: $text, prompt: Text(placeholder).foregroundStyle(Theme.secondaryText))
            .font(Theme.font(18, weight: .regular))
            .foregroundStyle(.primary)
            .tint(Theme.accent)
            .textInputAutocapitalization(.never)
            .autocorrectionDisabled()
            .submitLabel(.search)
            .onSubmit { onSubmit?() }

        if let focusBinding {
            field.focused(focusBinding)
        } else {
            field
        }
    }
}

/// Reference-style Play / Shuffle button: 42pt tall capsule, secondary system fill,
/// primary label, identical size for both actions.
struct PlaybackActionButton: View {
    let title: String
    let systemName: String
    var prominent: Bool = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 10) {
                Image(systemName: systemName)
                    .font(.system(size: 17, weight: .bold))
                Text(title)
                    .font(Theme.font(18, weight: .semibold))
            }
            .foregroundStyle(.primary)
            .frame(maxWidth: .infinity)
            .frame(height: 42)
            .background {
                Capsule().fill(Color(uiColor: .secondarySystemBackground))
            }
            .contentShape(Capsule())
        }
        .buttonStyle(PressableButtonStyle(scale: 0.97))
        .accessibilityLabel(title)
    }
}

/// Horizontal Play / Shuffle pair matching the reference: equal widths, 16pt gap.
struct PlayShuffleRow: View {
    let onPlay: () -> Void
    let onShuffle: () -> Void

    var body: some View {
        HStack(spacing: 16) {
            PlaybackActionButton(title: "Play", systemName: "play.fill", action: onPlay)
            PlaybackActionButton(title: "Shuffle", systemName: "shuffle", action: onShuffle)
        }
        .padding(.horizontal, Theme.horizontalPadding)
    }
}

/// Small capsule chip, e.g. search scopes.
struct FilterChip: View {
    let title: String
    let isSelected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(Theme.font(15, weight: .semibold))
                .foregroundStyle(isSelected ? Color(uiColor: .systemBackground) : Color.primary)
                .padding(.horizontal, 16)
                .frame(height: 36)
                .background {
                    if isSelected {
                        Capsule().fill(Theme.accent)
                    } else {
                        Capsule().fill(Color.primary.opacity(0.08))
                    }
                }
        }
        .buttonStyle(PressableButtonStyle(scale: 0.96))
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

// MARK: - Empty states

struct EmptyStateView: View {
    let systemName: String
    let title: String
    let message: String
    var actionTitle: String? = nil
    var action: (() -> Void)? = nil

    var body: some View {
        VStack(spacing: 14) {
            Image(systemName: systemName)
                .font(.system(size: 38, weight: .medium))
                .foregroundStyle(Theme.tertiaryText)
                .padding(.bottom, 2)

            Text(title)
                .font(Theme.font(21, weight: .bold))
                .foregroundStyle(.primary)
                .multilineTextAlignment(.center)

            Text(message)
                .font(Theme.font(15, weight: .regular))
                .foregroundStyle(Theme.secondaryText)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)

            if let actionTitle, let action {
                Button(action: action) {
                    Text(actionTitle)
                        .font(Theme.font(16, weight: .semibold))
                        .padding(.horizontal, 24)
                        .frame(height: 46)
                }
                .buttonStyle(.glass)
                .buttonBorderShape(.capsule)
                .padding(.top, 4)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 46)
        .padding(.horizontal, 28)
    }
}

/// Fallback for an invalid route or a removed library item.
struct MissingContentView: View {
    let onBack: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            ScreenTopBar(onBack: onBack)
            Spacer()
            EmptyStateView(
                systemName: "questionmark.folder",
                title: "Nothing Here",
                message: "This item is no longer in your Apple Music library.",
                actionTitle: "Go Back",
                action: onBack
            )
            Spacer()
        }
    }
}

/// Monochrome server icon inside a rounded border matching the Apple Music/Stash
/// footer icon assets.
struct FooterServerIcon: View {
    let assetName: String
    var inset: CGFloat = 6

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 7, style: .continuous)
                .strokeBorder(Theme.secondaryText, lineWidth: 1)
            Image(assetName)
                .renderingMode(.template)
                .resizable()
                .scaledToFit()
                .foregroundStyle(Theme.secondaryText)
                .padding(inset)
        }
        .frame(width: 32, height: 32)
        .accessibilityHidden(true)
    }
}

/// Monochrome SF Symbol inside the same rounded border used by footer source icons.
struct FooterSymbolIcon: View {
    let systemName: String

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 7, style: .continuous)
                .strokeBorder(Theme.secondaryText, lineWidth: 1)
            Image(systemName: systemName)
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(Theme.secondaryText)
        }
        .frame(width: 32, height: 32)
        .accessibilityHidden(true)
    }
}

/// Footer block with an icon spanning two rows of text on its right.
struct FooterInfoRow<Icon: View>: View {
    let title: String
    let message: String
    private let icon: Icon

    init(title: String, message: String, @ViewBuilder icon: () -> Icon) {
        self.title = title
        self.message = message
        self.icon = icon()
    }

    var body: some View {
        HStack(alignment: .center, spacing: 12) {
            icon
                .frame(width: 32, height: 36, alignment: .center)

            VStack(alignment: .leading, spacing: 4) {
                Text(title)
                    .font(Theme.font(13, weight: .medium))
                    .foregroundStyle(Theme.secondaryText)
                Text(message)
                    .font(Theme.font(13, weight: .regular))
                    .foregroundStyle(Theme.tertiaryText)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}
