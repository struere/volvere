#!/usr/bin/env node
// Builds the generated inputs of the documentation site from the repository's
// own Markdown docs. Nothing generated is committed; run it before `astro dev`
// or `astro build` (see package.json).
//
//   src/content/docs/       pages (plain .md, two .mdx)
//   src/content/fragments/  plain .md bodies embedded via MdFragment
//   src/data/*.json         benchmark and quick-start data

import { existsSync, mkdirSync, readFileSync, rmSync, statSync, writeFileSync } from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';
import { LIBRARY } from '../src/lib/library.mjs';
import { REPO_URL, withBase } from '../src/lib/site.mjs';

const SITE_DIR = path.resolve(fileURLToPath(new URL('../', import.meta.url)));
const ROOT = path.resolve(SITE_DIR, '../..');
const BLOB_URL = `${REPO_URL}/blob/main/`;
const TREE_URL = `${REPO_URL}/tree/main/`;
const VERBOSE = process.argv.includes('--verbose');

function fail(message) {
	throw new Error(message);
}

function assert(condition, message) {
	if (!condition) fail(message);
}

function readText(rel) {
	const abs = path.join(ROOT, rel);
	assert(existsSync(abs), `missing input file: ${rel}`);
	return readFileSync(abs, 'utf8').replace(/^\uFEFF/, '').replace(/\r\n?/g, '\n');
}

function ensureDir(abs) {
	mkdirSync(abs, { recursive: true });
}

function writeOut(abs, text) {
	ensureDir(path.dirname(abs));
	writeFileSync(abs, text.endsWith('\n') ? text : `${text}\n`);
}

function writeJson(rel, data) {
	writeOut(path.join(SITE_DIR, rel), JSON.stringify(data, null, 2));
}

// ---------------------------------------------------------------------------
// Markdown structure (fence-aware, matching Celer)
// ---------------------------------------------------------------------------

const FENCE = /^(\s*(?:>\s?)*)(`{3,}|~{3,})(.*)$/;
const HEADING = /^ {0,3}(#{1,6})[ \t]+(.+?)[ \t]*$/;

function classify(lines) {
	const kinds = new Array(lines.length);
	let open = null;
	for (let i = 0; i < lines.length; i++) {
		const m = FENCE.exec(lines[i]);
		if (!open) {
			if (m && !(m[2][0] === '`' && m[3].includes('`'))) {
				open = { ch: m[2][0], len: m[2].length };
				kinds[i] = 'open';
			} else {
				kinds[i] = 'text';
			}
		} else if (m && m[2][0] === open.ch && m[2].length >= open.len && m[3].trim() === '') {
			open = null;
			kinds[i] = 'close';
		} else {
			kinds[i] = 'code';
		}
	}
	assert(open === null, 'unterminated code fence');
	return kinds;
}

function headingsOf(lines) {
	const kinds = classify(lines);
	const out = [];
	for (let i = 0; i < lines.length; i++) {
		if (kinds[i] !== 'text') continue;
		const m = HEADING.exec(lines[i]);
		if (m) out.push({ index: i, level: m[1].length, text: m[2].replace(/\s+#+\s*$/, '').trim() });
	}
	return out;
}

function headingPlainText(text) {
	return text
		.replace(/!\[([^\]]*)\]\([^)]*\)/g, '$1')
		.replace(/\[([^\]]*)\]\([^)]*\)/g, '$1')
		.replace(/`/g, '')
		.replace(/[*]/g, '')
		.replace(/<[^>]+>/g, '');
}

function slugify(text) {
	return headingPlainText(text)
		.toLowerCase()
		.replace(/[^\p{L}\p{M}\p{N}\p{Pc}\- ]/gu, '')
		.replace(/ /g, '-');
}

function slugSetOf(markdown) {
	const seen = new Map();
	const slugs = new Set();
	for (const h of headingsOf(markdown.split('\n'))) {
		const base = slugify(h.text);
		const count = seen.get(base) ?? 0;
		seen.set(base, count + 1);
		slugs.add(count === 0 ? base : `${base}-${count}`);
	}
	return slugs;
}

function trimBlank(lines) {
	let a = 0;
	let b = lines.length;
	while (a < b && lines[a].trim() === '') a++;
	while (b > a && lines[b - 1].trim() === '') b--;
	return lines.slice(a, b);
}

function section(markdown, level, matcher, label) {
	const lines = markdown.split('\n');
	const heads = headingsOf(lines);
	const found = heads.filter((h) => h.level === level && (typeof matcher === 'string' ? h.text === matcher : matcher(h.text)));
	assert(found.length === 1, `expected exactly one ${'#'.repeat(level)} section "${label ?? matcher}", found ${found.length}`);
	const head = found[0];
	const next = heads.find((h) => h.index > head.index && h.level <= level);
	const end = next ? next.index : lines.length;
	return { title: head.text, level, body: trimBlank(lines.slice(head.index + 1, end)).join('\n') };
}

function stripH1(markdown, file) {
	const lines = markdown.split('\n');
	let first = 0;
	while (first < lines.length && lines[first].trim() === '') first++;
	assert(/^# \S/.test(lines[first] ?? ''), `${file} does not start with a "# Title" line`);
	const rest = lines.slice(first + 1);
	const others = headingsOf(rest).filter((h) => h.level === 1);
	assert(others.length === 0, `${file} has a second level-1 heading: "${others[0]?.text}"`);
	return trimBlank(rest).join('\n');
}

function fencedBlocks(markdown) {
	const lines = markdown.split('\n');
	const kinds = classify(lines);
	const blocks = [];
	let current = null;
	for (let i = 0; i < lines.length; i++) {
		if (kinds[i] === 'open') {
			current = { info: FENCE.exec(lines[i])[3].trim(), lines: [], start: i };
		} else if (kinds[i] === 'code') {
			current.lines.push(lines[i]);
		} else if (kinds[i] === 'close') {
			blocks.push({ info: current.info, code: current.lines.join('\n'), start: current.start, end: i });
			current = null;
		}
	}
	return { blocks, lines };
}

// ---------------------------------------------------------------------------
// Link rewriting
// ---------------------------------------------------------------------------

const SITE_ROUTES = {
	'docs/API.md': '/api/',
	'docs/DESIGN.md': '/design/',
	'CHANGELOG.md': '/changelog/',
};

const FRIENDLY_LABELS = {
	'docs/API.md': 'the API reference',
	'docs/DESIGN.md': 'the design notes',
	'CHANGELOG.md': 'the changelog',
};

const slugCache = new Map();
function slugsOfFile(rel) {
	if (!slugCache.has(rel)) slugCache.set(rel, slugSetOf(readText(rel)));
	return slugCache.get(rel);
}

const rewrittenLinks = [];

function rewriteTarget(raw, ctx) {
	if (/^(?:https?:|mailto:|tel:)/i.test(raw) || raw.startsWith('//')) return raw;

	if (raw.startsWith('#')) {
		const anchor = raw.slice(1);
		if (anchor) {
			assert(slugsOfFile(ctx.srcFile).has(anchor), `${ctx.srcFile}: link "${raw}" points at a heading that does not exist`);
		}
		return ctx.anchorBase ? `${withBase(ctx.anchorBase)}${raw}` : raw;
	}

	const hash = raw.indexOf('#');
	const rel = hash < 0 ? raw : raw.slice(0, hash);
	const anchor = hash < 0 ? '' : raw.slice(hash + 1);
	assert(rel !== '', `${ctx.srcFile}: empty link target "${raw}"`);
	assert(!/^[a-z][a-z0-9+.-]*:/i.test(rel), `${ctx.srcFile}: unsupported link scheme in "${raw}"`);

	const resolved = path.posix.normalize(path.posix.join(path.posix.dirname(ctx.srcFile), decodeURI(rel)));
	assert(!resolved.startsWith('..') && !path.posix.isAbsolute(resolved), `${ctx.srcFile}: link "${raw}" leaves the repository`);
	const abs = path.join(ROOT, resolved);
	assert(existsSync(abs), `${ctx.srcFile}: link "${raw}" points at ${resolved}, which does not exist`);

	const route = SITE_ROUTES[resolved];
	if (route) {
		if (anchor) assert(slugsOfFile(resolved).has(anchor), `${ctx.srcFile}: link "${raw}" points at "#${anchor}", which is not a heading of ${resolved}`);
		return anchor ? `${withBase(route)}#${anchor}` : withBase(route);
	}

	const isDir = statSync(abs).isDirectory();
	return `${isDir ? TREE_URL : BLOB_URL}${resolved}${anchor ? `#${anchor}` : ''}`;
}

const LINK = /(!?)\[((?:[^\[\]]|\[[^\]]*\])*)\]\(\s*(<[^>]*>|[^)\s]*)(\s+(?:"[^"]*"|'[^']*'))?\s*\)/g;

function maskCode(line) {
	const spans = [];
	let out = '';
	let i = 0;
	while (i < line.length) {
		if (line[i] !== '`') {
			out += line[i++];
			continue;
		}
		let n = 0;
		while (line[i + n] === '`') n++;
		let found = -1;
		let j = i + n;
		while (j < line.length) {
			const k = line.indexOf('`', j);
			if (k < 0) break;
			let m = 0;
			while (line[k + m] === '`') m++;
			if (m === n) {
				found = k;
				break;
			}
			j = k + m;
		}
		if (found < 0) {
			out += line.slice(i, i + n);
			i += n;
		} else {
			spans.push(line.slice(i, found + n));
			out += `\u0000${spans.length - 1}\u0000`;
			i = found + n;
		}
	}
	return { out, spans };
}

function unmask(text, spans) {
	return text.replace(/\u0000(\d+)\u0000/g, (_, k) => spans[Number(k)]);
}

function rewriteLinksInLine(line, ctx) {
	const { out, spans } = maskCode(line);
	const replaced = out.replace(LINK, (match, bang, label, rawTarget, title, offset) => {
		let target = rawTarget;
		if (target.startsWith('<')) target = target.slice(1, -1);
		if (bang) {
			assert(/^(?:https?:|data:)/i.test(target), `${ctx.srcFile}: relative image "${target}" is not supported`);
			return match;
		}
		const next = rewriteTarget(target, ctx);
		if (next === target) return match;

		let text = unmask(label, spans);
		const bare = target.split('#')[0];
		const normalized = path.posix.normalize(path.posix.join(path.posix.dirname(ctx.srcFile), bare));
		if (text.trim() === bare && FRIENDLY_LABELS[normalized]) {
			let friendly = FRIENDLY_LABELS[normalized];
			const prefix = out.slice(0, offset).replace(/^\s*(?:[-*+]\s+|>\s*|\d+\.\s+)*/, '');
			if (prefix === '' || /[.!?]\s+$/.test(prefix)) friendly = friendly[0].toUpperCase() + friendly.slice(1);
			text = friendly;
		}
		rewrittenLinks.push(`${ctx.srcFile}: ${target} -> ${next}  [${text}]`);
		return `[${text}](${next}${title ?? ''})`;
	});
	return unmask(replaced, spans);
}

function transform(markdown, ctx) {
	const lines = markdown.split('\n');
	const kinds = classify(lines);
	const shift = ctx.shift ?? 0;
	for (let i = 0; i < lines.length; i++) {
		if (kinds[i] === 'open') {
			const m = FENCE.exec(lines[i]);
			const words = m[3].trim().split(/\s+/);
			if (words[0] === 'lua') {
				words[0] = 'luau';
				lines[i] = `${m[1]}${m[2]}${words.join(' ')}`;
			}
		} else if (kinds[i] === 'text') {
			const h = HEADING.exec(lines[i]);
			if (h && shift !== 0) {
				const level = h[1].length + shift;
				assert(level >= 1 && level <= 6, `${ctx.srcFile}: heading "${h[2]}" would move to level ${level}`);
				lines[i] = `${'#'.repeat(level)} ${h[2]}`;
			}
			lines[i] = rewriteLinksInLine(lines[i], ctx);
		}
	}
	return lines.join('\n');
}

function frontmatter({ title, description, template, toc }) {
	const lines = ['---', `title: ${JSON.stringify(title)}`, `description: ${JSON.stringify(description)}`];
	if (template) lines.push(`template: ${template}`);
	lines.push('editUrl: false');
	if (toc) lines.push(`tableOfContents: { minHeadingLevel: ${toc.min}, maxHeadingLevel: ${toc.max} }`);
	lines.push('---', '');
	return lines.join('\n');
}

function assertMdxSafe(name, text) {
	const lines = text.replace(/^---\n[\s\S]*?\n---\n/, '').split('\n');
	const kinds = classify(lines);
	lines.forEach((line, i) => {
		if (kinds[i] !== 'text') return;
		if (/^\s*(?:import\s|<\/?[A-Z][A-Za-z]*[\s/>])/.test(line)) return;
		const prose = maskCode(line).out;
		assert(!/[{}<]/.test(prose), `${name}:${i + 1}: raw "{", "}" or "<" in MDX prose: ${line.trim()}`);
	});
}

// ---------------------------------------------------------------------------
// Data: benchmarks.json & quickstart.json
// ---------------------------------------------------------------------------

function readVersion() {
	const m = /\bVERSION\s*=\s*"([^"]+)"/.exec(readText('src/init.luau'));
	assert(m, 'src/init.luau has no VERSION = "..."');
	return m[1];
}

const UNITS = { ns: 1, 'µs': 1e3, ms: 1e6 };

/** Reads the first table under the "Benchmarks" heading of docs/DESIGN.md. */
function buildBenchmarks(version, benchmarkBody) {
	const table = benchmarkBody.split('\n').filter((line) => line.startsWith('|'));
	assert(table.length > 2, 'docs/DESIGN.md: no benchmark table');
	const cellsOf = (line) => line.split('|').slice(1, -1).map((cell) => cell.trim());
	const header = cellsOf(table[0]);
	const column = [/^(?:per op|per operation|median ns\/op|ns \/ op)$/i, /^median$/i]
		.map((pattern) => header.findIndex((name) => pattern.test(name)))
		.find((at) => at > 0);
	assert(column, `docs/DESIGN.md: no per-operation column in "${header.join(' | ')}"`);

	const unused = new Set(Object.keys(LIBRARY.benchmarks));
	const rows = table.slice(2).map((line) => {
		const cells = cellsOf(line);
		const id = cells[0].replace(/`/g, '');
		const label = LIBRARY.benchmarks[id];
		assert(label, `src/lib/library.mjs has no label for benchmark "${id}"`);
		unused.delete(id);
		const m = /^([\d.,]+)\s*(ns|µs|ms)?$/.exec(cells[column]);
		assert(m, `docs/DESIGN.md: "${cells[column]}" is not a time`);
		return { id, label, ns: Number(m[1].replace(/,/g, '')) * UNITS[m[2] ?? 'ns'] };
	});
	assert(unused.size === 0, `src/lib/library.mjs labels benchmarks that no longer exist: ${[...unused].join(', ')}`);

	const readings = LIBRARY.readings.map(({ label, benchmark }) => {
		const row = rows.find((r) => r.id === benchmark);
		assert(row, `src/lib/library.mjs: unknown benchmark "${benchmark}"`);
		return { label, ns: row.ns };
	});
	return { version, repoUrl: REPO_URL, rows, readings };
}

function buildQuickStart(readme) {
	const qs = section(readme, 2, 'Quick start', 'README Quick start').body;
	const heads = headingsOf(qs.split('\n')).filter((h) => h.level === 3);
	assert(heads.length >= 2, 'README Quick start needs at least two ### subsections');
	assert(heads.length === LIBRARY.tabs.length, `README Quick start has ${heads.length} subsections but src/lib/library.mjs names ${LIBRARY.tabs.length} tabs`);
	const tabs = heads.map((h, i) => {
		const { blocks } = fencedBlocks(section(qs, 3, h.text, `Quick start / ${h.text}`).body);
		assert(blocks.length >= 1, `Quick start / ${h.text}: no code block`);
		return { label: LIBRARY.tabs[i], code: blocks[0].code };
	});
	return { tabs };
}

// ---------------------------------------------------------------------------
// Main: clean generated folders and emit every page, fragment, and data file
// ---------------------------------------------------------------------------

function writePage(slug, meta, body) {
	writeOut(path.join(SITE_DIR, `src/content/docs/${slug}.md`), frontmatter(meta) + body);
}

function main() {
	for (const rel of ['src/content/docs', 'src/content/fragments']) {
		rmSync(path.join(SITE_DIR, rel), { recursive: true, force: true });
	}

	const { name } = LIBRARY;
	const version = readVersion();
	const readme = readText('README.md');
	const design = readText('docs/DESIGN.md');
	const changelog = readText('CHANGELOG.md');
	const benchmarkSection = section(design, 2, (t) => /^Benchmark/.test(t), 'DESIGN.md Benchmarks');
	const benchmarks = buildBenchmarks(version, benchmarkSection.body);
	writeJson('src/data/benchmarks.json', benchmarks);
	writeJson('src/data/quickstart.json', buildQuickStart(readme));

	// Latest release, shown on the home page
	const latestRelease = section(changelog, 2, (t) => t.startsWith(`${version} - `), `CHANGELOG ${version}`).body;
	writeOut(
		path.join(SITE_DIR, 'src/content/fragments/whats-new.md'),
		transform(latestRelease, { srcFile: 'CHANGELOG.md', anchorBase: '/changelog/' })
	);

	// 1. Home page (splash MDX)
	const indexMdx = [
		frontmatter({ title: LIBRARY.title, description: LIBRARY.description, template: 'splash' }),
		"import HomeLanding from '../../components/HomeLanding.astro';",
		"import MdFragment from '../../components/MdFragment.astro';",
		"import benchmarks from '../../data/benchmarks.json';",
		"import quickstart from '../../data/quickstart.json';",
		'',
		'<HomeLanding data={benchmarks} quickstart={quickstart}>',
		'\t<MdFragment slot="whats-new" id="whats-new" />',
		'</HomeLanding>',
	].join('\n');
	assertMdxSafe('index.mdx', indexMdx);
	writeOut(path.join(SITE_DIR, 'src/content/docs/index.mdx'), indexMdx);

	// 2. Getting started (README Install + Quick start + Why)
	const fromReadme = (heading) => `## ${heading}\n\n${transform(section(readme, 2, heading, `README ${heading}`).body, { srcFile: 'README.md' })}\n\n`;
	writePage(
		'getting-started',
		{ title: 'Getting started', description: LIBRARY.gettingStarted },
		fromReadme('Install') +
			fromReadme('Quick start') +
			fromReadme(`Why ${name}`) +
			`## Next steps\n\n- Read [the API reference](${withBase('/api/')}) for every function and type.\n- See how it works in [the design notes](${withBase('/design/')}).`
	);

	// 3. API reference
	writePage(
		'api',
		{ title: 'API reference', description: `Every function, option, guarantee and exported type in ${name}.` },
		transform(stripH1(readText('docs/API.md'), 'docs/API.md'), { srcFile: 'docs/API.md' })
	);

	// 4. Benchmarks (MDX: a chart above the table from DESIGN.md)
	const benchmarksMdx = [
		frontmatter({ title: 'Benchmarks', description: `What each ${name} operation costs, and how to measure it yourself.` }),
		"import BenchmarkChart from '../../components/BenchmarkChart.astro';",
		"import MdFragment from '../../components/MdFragment.astro';",
		"import benchmarks from '../../data/benchmarks.json';",
		'',
		'<BenchmarkChart rows={benchmarks.rows} />',
		'',
		'## Results',
		'',
		'<MdFragment id="benchmarks" />',
		'',
		'## Run them yourself',
		'',
		'On Windows, pinned to performance cores:',
		'',
		'```powershell',
		'powershell -NoProfile -ExecutionPolicy Bypass -File benchmarks/pinned.ps1 lune run benchmarks/bench.luau --mode interpreted --rounds 11',
		'```',
		'',
		'Anywhere else:',
		'',
		'```sh',
		'lune run benchmarks/bench.luau',
		'```',
	].join('\n');
	assertMdxSafe('benchmarks.mdx', benchmarksMdx);
	writeOut(path.join(SITE_DIR, 'src/content/docs/benchmarks.mdx'), benchmarksMdx);
	writeOut(
		path.join(SITE_DIR, 'src/content/fragments/benchmarks.md'),
		transform(benchmarkSection.body, { srcFile: 'docs/DESIGN.md', anchorBase: '/design/' })
	);

	// 5. Design (benchmarks have their own page)
	const designLines = stripH1(design, 'docs/DESIGN.md').split('\n');
	const heads = headingsOf(designLines);
	const from = heads.find((h) => h.level === 2 && h.text === benchmarkSection.title);
	const next = heads.find((h) => h.index > from.index && h.level <= 2);
	designLines.splice(from.index, (next ? next.index : designLines.length) - from.index);
	writePage(
		'design',
		{ title: 'Design', description: LIBRARY.design },
		transform(trimBlank(designLines).join('\n'), { srcFile: 'docs/DESIGN.md' }) +
			`\n\nMeasured costs are on [the benchmarks page](${withBase('/benchmarks/')}).`
	);

	// 6. Changelog
	writePage(
		'changelog',
		{ title: 'Changelog', description: `Release history for ${name}.` },
		transform(stripH1(changelog, 'CHANGELOG.md'), { srcFile: 'CHANGELOG.md' })
	);

	if (VERBOSE) for (const link of rewrittenLinks) console.log(`  link: ${link}`);
	console.log(`sync-docs: v${version}, 6 pages, ${benchmarks.rows.length} benchmark rows, ${rewrittenLinks.length} rewritten link(s)`);
}

main();
