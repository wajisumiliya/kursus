import { isIP } from 'node:net';

export function productionOrigin(value, setting) {
  let url;
  try {
    url = new URL(value);
  } catch {
    throw new Error(`${setting} must be a public HTTPS origin.`);
  }
  const hostname = url.hostname.replace(/\.$/, '');
  if (url.protocol !== 'https:' || !hostname.includes('.') ||
      isIP(hostname) || /(?:^|\.)(?:localhost|local|internal)$/.test(hostname) ||
      url.username || url.password || url.pathname !== '/' || url.search || url.hash) {
    throw new Error(`${setting} must be a public HTTPS origin.`);
  }
  return url.origin;
}
