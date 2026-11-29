.pragma library

function fit(length, preferred, minimum, spacing, widgets, extraWidth, itemCount) {
    const gripWidth = 12;
    const fixed = 2 + widgets;
    const total = fixed + itemCount;
    if (total * (preferred + spacing) + gripWidth + extraWidth <= length)
        return {compact: false, edge: preferred, spacing: spacing, slots: itemCount};

    if (total * (preferred + spacing) + gripWidth <= length)
        return {compact: true, edge: preferred, spacing: spacing, slots: itemCount};

    const gap = 3;
    const fitted = Math.floor((length - gripWidth) / total) - gap;
    const edge = Math.min(preferred, Math.max(minimum, fitted));
    const capacity = Math.floor((length - gripWidth) / (edge + gap));
    const slots = capacity >= total ? itemCount : Math.max(0, capacity - fixed - 1);
    return {compact: true, edge: edge, spacing: gap, slots: slots};
}

function widgetDrop(widgets, from, delta) {
    const source = widgets[from];
    const last = widgets[widgets.length - 1];
    const offset = Math.max(widgets[0].start - source.start,
        Math.min(last.start + last.size - source.start - source.size, delta));
    let index = from;
    if (offset < 0) {
        while (index > 0 && source.start + offset < widgets[index - 1].start + widgets[index - 1].size / 2)
            --index;
    } else {
        while (index < widgets.length - 1 && source.start + source.size + offset > widgets[index + 1].start + widgets[index + 1].size / 2)
            ++index;
    }
    return {index, offset};
}
