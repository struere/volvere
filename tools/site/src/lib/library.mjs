// Everything on the site that is specific to this library.
// Benchmark ids match the first column of the table in docs/DESIGN.md.
export const LIBRARY = {
	id: 'volvere',
	name: 'Volvere',
	title: 'Virtual lists & grids for Roblox',
	description: 'Fast, strictly typed headless virtual lists and grids for Roblox and Luau.',
	summary:
		'Volvere works out which rows of a long list are on screen, so you only create those. It returns positions and indices and leaves the interface to you.',
	gettingStarted: 'Install Volvere, window a list or grid, and recycle its rows.',
	design: 'Constant-time fixed lists, Fenwick trees for variable rows, and slot recycling.',
	tabs: ['Fixed rows', 'Variable rows', 'Grid', 'Frame budget'],
	readings: [
		{ label: 'Query, fixed', benchmark: 'list_fixed_100k_query (100k ops)' },
		{ label: 'Query, variable', benchmark: 'list_var_100k_fenwick_query (50k ops)' },
		{ label: 'Resize a row', benchmark: 'list_var_100k_fenwick_SetItemSize (50k ops)' },
	],
	benchmarks: {
		'list_fixed_100k_query (100k ops)': 'Fixed: query',
		'list_var_100k_build_SetItemSizes (N=100k)': 'Variable: set all 100,000 sizes',
		'list_var_100k_fenwick_query (50k ops)': 'Variable: query',
		'list_var_100k_fenwick_SetItemSize (50k ops)': 'Variable: resize one row',
		'list_var_100k_fenwick_IndexAtOffset (100k ops)': 'Variable: row at offset',
		'grid_100k_query (100k ops)': 'Grid: query',
		'list_fixed_100k_AssignSlots_20 (20k ops)': 'Fixed: assign 20 slots',
		'list_var_100k_AssignSlots_20 (20k ops)': 'Variable: assign 20 slots',
	},
	capabilitiesTitle: 'What Volvere works out',
	capabilities: [
		{
			title: 'What is on screen',
			text: 'Give it a scroll position and a viewport size. You get the first and last index, the padding around them, and any extra rows you want ready on each side.',
		},
		{
			title: 'Rows of any height',
			text: 'Equal rows cost plain arithmetic. Give one a different size and the list switches to a tree, where resizing or finding a row among 100,000 takes a few steps.',
		},
		{
			title: 'Which rows to reuse',
			text: 'Every item keeps the same slot while it is visible. Scrolling by one row rebinds one frame instead of all of them.',
		},
		{
			title: 'Work spread over frames',
			text: 'A budget runs a long job in slices of the time you allow and always finishes at least one item, so slow frames cannot starve it.',
		},
	],
};

export const ECOSYSTEM = [
	{ id: 'celer', name: 'Celer', role: 'Networking' },
	{ id: 'nuntiare', name: 'Nuntiare', role: 'Signals' },
	{ id: 'purgare', name: 'Purgare', role: 'Cleanup' },
	{ id: 'servare', name: 'Servare', role: 'Collections' },
	{ id: 'indicare', name: 'Indicare', role: 'Mouse' },
	{ id: 'fluere', name: 'Fluere', role: 'Reactive state' },
	{ id: 'movere', name: 'Movere', role: 'Animation' },
	{ id: 'premere', name: 'Premere', role: 'Input' },
	{ id: 'volvere', name: 'Volvere', role: 'Virtual lists' },
	{ id: 'tingere', name: 'Tingere', role: 'Color' },
	{ id: 'condere', name: 'Condere', role: 'Config' },
];
