import CakraCore
import Foundation

/// Groups (like OCAD/Illustrator): Group ⌘G ties the selected objects together, Ungroup ⌥⌘G loosens them (⇧⌘G is
/// north lines). In the Move Tool a click on one member selects the whole group, shown in one box to move, scale and
/// rotate together; a double-click edits that one object in the Node Tool. The Node and Corner Tools work on the single
/// object under the pointer.
extension WorkspaceModel {
    /// The visible, unlocked objects of `f`'s group (f included), or just `f` when it isn't grouped.
    func groupMembers(of f: Feature) -> [Feature] {
        guard let g = f.groupID else { return [f] }
        let members = features.filter { $0.groupID == g && $0.isVisible && !$0.isLocked }
        return members.isEmpty ? [f] : members
    }

    /// Move Tool click: the object, or its whole group (the clicked object stays the primary one).
    func selectObject(_ f: Feature) {
        select(f)
        let others = groupMembers(of: f).filter { $0.id != f.id }
        extraSelectedIDs = Set(others.map(\.id))
    }

    /// At least two objects selected that aren't already exactly one group.
    var canGroupSelection: Bool {
        let sel = selection
        guard sel.count >= 2 else { return false }
        let ids = Set(sel.map(\.groupID))
        guard ids.count == 1, let g = ids.first ?? nil else { return true }
        return features.contains { $0.groupID == g && !selectedIDs.contains($0.id) }
    }

    var canUngroupSelection: Bool { selection.contains { $0.groupID != nil } }

    /// Group the selected objects (one undo step). Objects already in a group join the new one.
    func groupSelection() {
        guard canGroupSelection else { return }
        let ids = selectedIDs, g = UUID()
        editFeatures { list in
            for i in list.indices where ids.contains(list[i].id) { list[i].groupID = g }
        }
        notice = "\(ids.count) objects grouped."
    }

    /// Ungroup the selected objects (one undo step); they stay selected.
    func ungroupSelection() {
        guard canUngroupSelection else { return }
        let ids = selectedIDs
        editFeatures { list in
            for i in list.indices where ids.contains(list[i].id) { list[i].groupID = nil }
        }
        notice = "Ungrouped."
    }
}
