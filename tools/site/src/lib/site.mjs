// Single source of truth for the deployed site origin, base path, and repo URLs.
export const SITE_ORIGIN = 'https://struere.github.io';
export const BASE_PATH = '/volvere';
export const REPO_URL = 'https://github.com/struere/volvere';
export const REPO_BRANCH = 'main';

const NORMALIZED_BASE = BASE_PATH === '/' ? '' : BASE_PATH.replace(/\/+$/, '');

/** Prepends the configured base path to a site-root path like "/api/". */
export function withBase(route) {
	if (!route) return `${NORMALIZED_BASE}/`;
	const clean = route.startsWith('/') ? route : `/${route}`;
	if (NORMALIZED_BASE && (clean === NORMALIZED_BASE || clean.startsWith(`${NORMALIZED_BASE}/`))) {
		return clean;
	}
	return `${NORMALIZED_BASE}${clean}`;
}
