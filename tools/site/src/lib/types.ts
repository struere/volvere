export interface BenchmarkRow {
	id: string;
	label: string;
	ns: number;
}

export interface BenchmarksData {
	version: string;
	repoUrl: string;
	rows: BenchmarkRow[];
	readings: { label: string; ns: number }[];
}

export interface QuickStartData {
	tabs: { label: string; code: string }[];
}
