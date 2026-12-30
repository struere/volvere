import { defineConfig } from 'astro/config';
import starlight from '@astrojs/starlight';
import { BASE_PATH, REPO_URL, SITE_ORIGIN } from './src/lib/site.mjs';

export default defineConfig({
	site: SITE_ORIGIN,
	base: BASE_PATH,
	outDir: '../../public',
	// Keep the space at a line break inside text. The default drops it, which joins words to inline code.
	compressHTML: true,
	integrations: [
		starlight({
			title: 'Volvere',
			description: 'Fast, strictly typed headless virtual lists and grids for Roblox and Luau.',
			logo: {
				src: './src/assets/volvere-mark.svg',
				alt: 'Volvere',
			},
			favicon: '/favicon.svg',
			social: [
				{
					icon: 'github',
					label: 'GitHub',
					href: REPO_URL,
				},
			],
			customCss: [
				'@fontsource-variable/geist',
				'@fontsource-variable/geist-mono',
				'./src/styles/custom.css',
			],
			expressiveCode: {
				themes: ['github-dark-default', 'github-light-default'],
				useStarlightUiThemeColors: true,
				styleOverrides: {
					borderRadius: '0.625rem',
					borderWidth: '1px',
					codeFontFamily: "'Geist Mono Variable', ui-monospace, SFMono-Regular, Menlo, Consolas, monospace",
					codeFontSize: '0.84375rem',
					codeLineHeight: '1.6',
				},
			},
			markdown: {
				processedDirs: ['./src/content/fragments/'],
			},
			sidebar: [
				{
					label: 'Start Here',
					items: [
						{ label: 'Overview', link: '/' },
						{ label: 'Getting started', slug: 'getting-started' },
					],
				},
				{
					label: 'Reference',
					items: [{ label: 'API reference', slug: 'api' }],
				},
				{
					label: 'Internals & Data',
					items: [
						{ label: 'Benchmarks', slug: 'benchmarks' },
						{ label: 'Design', slug: 'design' },
						{ label: 'Changelog', slug: 'changelog' },
					],
				},
			],
		}),
	],
});
