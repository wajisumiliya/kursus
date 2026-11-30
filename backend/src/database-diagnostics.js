// The caller supplies a code-owned phase name. PostgreSQL's message, detail,
// context and query can contain employee records or credentials.
export function logDevelopmentDatabaseError(phase, error) {
  if (process.env.NODE_ENV !== 'development') return;
  const sqlState = typeof error?.code === 'string' && /^[0-9A-Z]{5}$/.test(error.code)
    ? error.code
    : 'unavailable';
  console.error('PostgreSQL initialization failed', { phase, sqlState });
}
