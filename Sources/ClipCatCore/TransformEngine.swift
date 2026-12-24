// SPDX-License-Identifier: MIT
import Foundation

/// A chip shown in the preview's transform row.
public struct TransformChip: Equatable, Sendable {
    public let id: String        // builtin id, or "custom:<uuid>"
    public let title: String
    public let isCustom: Bool

    public init(id: String, title: String, isCustom: Bool) {
        self.id = id
        self.title = title
        self.isCustom = isCustom
    }
}

/// Runs custom transforms and evaluates their conditions/rules.
public enum TransformEngine {

    // MARK: - Apply

    public static func apply(_ transform: CustomTransform, to text: String) -> String {
        var current = text
        for step in transform.steps {
            switch step {
            case .regex(let pattern, let template, let ignoreCase):
                let options: NSRegularExpression.Options = ignoreCase ? [.caseInsensitive] : []
                guard let regex = try? NSRegularExpression(pattern: pattern, options: options) else { continue }
                let range = NSRange(current.startIndex..<current.endIndex, in: current)
                current = regex.stringByReplacingMatches(in: current, options: [], range: range, withTemplate: template)
            case .builtin(let id):
                if let out = BuiltinTransforms.apply(id: id, to: current) { current = out }
            }
        }
        return current
    }

    // MARK: - Conditions

    public static func matches(_ conditions: TransformConditions, context: TransformContext) -> Bool {
        if !conditions.types.isEmpty && !conditions.types.contains(context.kind.rawValue) {
            return false
        }
        if !conditions.apps.isEmpty {
            guard let app = context.appBundleID, conditions.apps.contains(app) else { return false }
        }
        if !conditions.sites.isEmpty {
            guard let host = context.sourceURL.flatMap({ URLComponents(string: $0)?.host ?? URL(string: $0)?.host })?.lowercased() else { return false }
            let ok = conditions.sites.contains { site in
                let s = site.lowercased().trimmingCharacters(in: .whitespaces)
                return host == s || host.hasSuffix("." + s)
            }
            if !ok { return false }
        }
        let value = conditions.contentValue
        switch conditions.contentMode {
        case "contains":
            if value.isEmpty { return false }
            return context.text.range(of: value, options: [.caseInsensitive]) != nil
        case "regex":
            if value.isEmpty { return false }
            return SearchEngine.regexMatch(query: value, in: context.text)
        case "minLines":
            guard let n = Int(value), n > 0 else { return false }
            let lines = context.text.components(separatedBy: "\n").filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty }
            return lines.count >= n
        default:
            return true
        }
    }

    /// Returns the first automatic rule whose conditions match, if any.
    public static func autoApplyRule(in transforms: [CustomTransform], context: TransformContext) -> CustomTransform? {
        for t in transforms where t.isAuto && !t.conditions.isEmpty && t.isEnabled {
            if matches(t.conditions, context: context) { return t }
        }
        return nil
    }

    // MARK: - Chips

    /// Built-in + custom chips available for a content kind, in display order.
    public static func chips(
        for kind: ContentKind,
        quickButtons: [String]? = nil,
        custom: [CustomTransform] = []
    ) -> [TransformChip] {
        guard kind.isTextual else { return [] }
        var result: [TransformChip] = []
        var seen = Set<String>()

        let builtinIDs = quickButtons ?? BuiltinTransforms.defaultQuickButtons(for: kind)
        for id in builtinIDs where BuiltinTransforms.isApplicable(id: id, kind: kind) {
            if let def = BuiltinTransforms.definition(id: id), seen.insert(id).inserted {
                result.append(TransformChip(id: id, title: def.title, isCustom: false))
            }
        }

        for t in custom where t.isEnabled && !t.name.isEmpty {
            let applies: Bool
            if t.types.isEmpty || t.types.contains("*") {
                applies = true
            } else {
                applies = t.types.contains(kind.rawValue)
            }
            if applies {
                result.append(TransformChip(id: "custom:" + t.id, title: t.name, isCustom: true))
            }
        }
        return result
    }

    /// Applies a chip id ("builtinID" or "custom:<uuid>") to text.
    public static func applyChip(id: String, to text: String, custom: [CustomTransform]) -> String {
        if id.hasPrefix("custom:") {
            let uuid = String(id.dropFirst(7))
            if let t = custom.first(where: { $0.id == uuid }) {
                return apply(t, to: text)
            }
            return text
        }
        return BuiltinTransforms.apply(id: id, to: text) ?? text
    }
}
