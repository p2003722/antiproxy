export const invoke: (requestJson: string) => string;
export const invokeAsync: (requestJson: string) => Promise<string>;
export const fetchWebCookie: (url: string, incognito: boolean, includeHttpOnly: boolean) => string;
