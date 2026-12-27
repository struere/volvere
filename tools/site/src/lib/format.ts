/** Formats nanoseconds with three significant digits: 152 ns, 1.18 µs, 16.7 ms. */
export function formatTime(ns: number): string {
	const [value, unit] = ns >= 1e6 ? [ns / 1e6, 'ms'] : ns >= 1e3 ? [ns / 1e3, 'µs'] : [ns, 'ns'];
	return `${Number(value.toPrecision(3))} ${unit}`;
}
