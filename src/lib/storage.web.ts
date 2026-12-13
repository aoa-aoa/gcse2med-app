// In the browser preview, the browser's own localStorage is used.
export const sessionStorage = typeof window === "undefined" ? undefined : window.localStorage;
