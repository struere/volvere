// VirtualList:Query and AssignSlots for equal rows, from src/init.luau.
export interface Range {
	first: number;
	last: number;
}

export function query(count: number, itemSize: number, gap: number, scroll: number, viewport: number, overscan: number): Range {
	const stride = itemSize + gap;
	const total = Math.max(0, count * stride - gap);
	const end = scroll + viewport;
	if (count === 0 || viewport <= 0 || end <= 0 || scroll >= total) return { first: 1, last: 0 };
	const rawFirst = scroll <= 0 ? 1 : Math.floor((scroll + gap) / stride) + 1;
	const rawLast = Math.min(count, Math.ceil(end / stride));
	if (rawFirst > rawLast && overscan === 0) return { first: 1, last: 0 };
	return { first: Math.max(1, rawFirst - overscan), last: Math.min(count, rawLast + overscan) };
}

/** Slot 1..capacity that shows item `index`. */
export function slotOf(index: number, capacity: number): number {
	return ((index - 1) % capacity) + 1;
}
