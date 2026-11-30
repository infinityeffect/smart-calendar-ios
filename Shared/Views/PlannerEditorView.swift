import SwiftUI

/// 可复用的 Apple 风格智能规划确认列表（同时用于 iOS 共享扩展弹窗 & 宿主 App）
struct PlannerEditorView: View {
    @Binding var items: [PlannedItem]
    let engineUsed: String
    let notice: String
    let onRecomputeConflicts: () -> Void
    let onAutoResolveAll: () -> Void
    let onCommit: () -> Void
    let isCommitting: Bool

    private var selectedCount: Int {
        items.filter(\.selected).count
    }

    private var conflictCount: Int {
        items.filter { $0.selected && !$0.conflicts.isEmpty }.count
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if !notice.isEmpty {
                HStack(alignment: .top, spacing: 8) {
                    Image(systemName: "info.circle.fill")
                        .foregroundStyle(.orange)
                    Text(notice)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                .padding(10)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Color.orange.opacity(0.1))
                .clipShape(RoundedRectangle(cornerRadius: 10))
            }

            if !items.isEmpty {
                // Summary & One-Tap Auto-Resolve Bar
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("已识别 \(items.count) 项 · \(engineUsed)")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.secondary)
                        if conflictCount > 0 {
                            Text("⚠ 发现 \(conflictCount) 处与苹果日历时段重叠")
                                .font(.caption2.weight(.semibold))
                                .foregroundStyle(.red)
                        } else {
                            Text("✓ 与苹果日历现有日程无冲突")
                                .font(.caption2.weight(.semibold))
                                .foregroundStyle(.green)
                        }
                    }
                    Spacer()
                    if conflictCount > 0 {
                        Button {
                            onAutoResolveAll()
                        } label: {
                            Label("一键避冲突", systemImage: "sparkles")
                                .font(.caption.weight(.semibold))
                        }
                        .buttonStyle(.bordered)
                        .tint(.blue)
                    }
                }

                // Editable Cards
                ForEach($items) { $item in
                    PlannedItemCard(
                        item: $item,
                        onTimeChanged: onRecomputeConflicts,
                        onDelete: {
                            items.removeAll { $0.id == item.id }
                            onRecomputeConflicts()
                        }
                    )
                }

                // Primary Save Button
                Button {
                    onCommit()
                } label: {
                    HStack {
                        if isCommitting {
                            ProgressView().tint(.white)
                        } else {
                            Image(systemName: "calendar.badge.plus")
                        }
                        Text("写入原装苹果日历与提醒 (\(selectedCount) 项)")
                            .fontWeight(.semibold)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 6)
                }
                .buttonStyle(.borderedProminent)
                .tint(.blue)
                .disabled(selectedCount == 0 || isCommitting)
            }
        }
    }
}

private struct PlannedItemCard: View {
    @Binding var item: PlannedItem
    let onTimeChanged: () -> Void
    let onDelete: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Button {
                    item.selected.toggle()
                    onTimeChanged()
                } label: {
                    Image(systemName: item.selected ? "checkmark.circle.fill" : "circle")
                        .font(.title3)
                        .foregroundStyle(item.selected ? .blue : .secondary)
                }
                .buttonStyle(.plain)

                Picker("类型", selection: $item.kind) {
                    Text("📅 日程").tag(PlannedKind.event)
                    Text("⭕ 提醒").tag(PlannedKind.reminder)
                }
                .pickerStyle(.segmented)
                .frame(width: 142)
                .onChange(of: item.kind) { _, _ in onTimeChanged() }

                Spacer()

                Text(item.engineTag)
                    .font(.caption2)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(Color.purple.opacity(0.12))
                    .foregroundStyle(.purple)
                    .clipShape(Capsule())

                Button(role: .destructive) {
                    onDelete()
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
            }

            TextField("日程或提醒标题", text: $item.title)
                .font(.headline)

            Toggle("全天", isOn: $item.isAllDay)
                .font(.caption)
                .onChange(of: item.isAllDay) { _, _ in onTimeChanged() }

            DatePicker(
                item.kind == .reminder ? "截止时间" : "开始",
                selection: $item.startDate,
                displayedComponents: item.isAllDay ? [.date] : [.date, .hourAndMinute]
            )
            .font(.subheadline)
            .onChange(of: item.startDate) { _, newStart in
                if item.endDate <= newStart {
                    item.endDate = newStart.addingTimeInterval(3600)
                }
                onTimeChanged()
            }

            if item.kind == .event && !item.isAllDay {
                DatePicker(
                    "结束",
                    selection: $item.endDate,
                    in: item.startDate...,
                    displayedComponents: [.date, .hourAndMinute]
                )
                .font(.subheadline)
                .onChange(of: item.endDate) { _, _ in onTimeChanged() }
            }

            if item.kind == .reminder {
                HStack {
                    Text("优先级")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Spacer()
                    Picker("优先级", selection: $item.priority) {
                        ForEach(PlannedPriority.allCases) { p in
                            Text(p.label).tag(p)
                        }
                    }
                    .pickerStyle(.menu)
                }
            }

            if !item.location.isEmpty {
                HStack(spacing: 4) {
                    Image(systemName: "mappin.and.ellipse")
                    Text(item.location)
                }
                .font(.caption)
                .foregroundStyle(.secondary)
            }

            if !item.urlString.isEmpty {
                HStack(spacing: 4) {
                    Image(systemName: "link")
                    Text(item.urlString)
                        .lineLimit(1)
                }
                .font(.caption)
                .foregroundStyle(.blue)
            }

            if !item.conflicts.isEmpty && item.selected {
                VStack(alignment: .leading, spacing: 6) {
                    Text("⚠ 与「\(item.conflicts.map(\.title).joined(separator: "、"))」时间重叠")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.red)
                    if !item.suggestions.isEmpty {
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 6) {
                                ForEach(item.suggestions) { slot in
                                    Button("✦ 改至 \(slot.label)") {
                                        item.startDate = slot.startDate
                                        item.endDate = slot.endDate
                                        item.isAllDay = false
                                        onTimeChanged()
                                    }
                                    .font(.caption.weight(.semibold))
                                    .buttonStyle(.bordered)
                                    .tint(.blue)
                                }
                            }
                        }
                    }
                }
                .padding(8)
                .background(Color.red.opacity(0.08))
                .clipShape(RoundedRectangle(cornerRadius: 10))
            }
        }
        .padding(12)
        .background(Color(.secondarySystemGroupedBackground))
        .clipShape(RoundedRectangle(cornerRadius: 14))
        .overlay(
            RoundedRectangle(cornerRadius: 14)
                .stroke(item.selected && !item.conflicts.isEmpty ? Color.red.opacity(0.55) : Color.clear, lineWidth: 1.2)
        )
        .opacity(item.selected ? 1.0 : 0.52)
    }
}
