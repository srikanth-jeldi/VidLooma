const accountPattern = /^[a-f0-9]{32}$/i;
const databasePattern = /^[a-f0-9]{8}(?:-[a-f0-9]{4}){3}-[a-f0-9]{12}$/i;

export class D1QueryError extends Error {
  constructor({ status, duplicate = false }) {
    super('Database request failed.');
    this.name = 'D1QueryError';
    this.status = status;
    this.duplicate = duplicate;
  }
}

export function createD1Client(env = process.env, { fetchImpl = globalThis.fetch } = {}) {
  const accountId = env.D1_ACCOUNT_ID?.trim();
  const databaseId = env.D1_DATABASE_ID?.trim();
  const token = env.D1_API_TOKEN?.trim();
  if (!accountId && !databaseId && !token) return null;
  if (!accountPattern.test(accountId || '') || !databasePattern.test(databaseId || '') || !token) {
    throw new Error('Configure D1_ACCOUNT_ID, D1_DATABASE_ID, and D1_API_TOKEN together.');
  }

  const endpoint = 'https://api.cloudflare.com/client/v4/accounts/' + accountId + '/d1/database/' + databaseId + '/query';
  const headers = { Authorization: 'Bearer ' + token, 'Content-Type': 'application/json' };

  function statement(sql, params = []) {
    return { sql, params: params.map(value => Number.isSafeInteger(value) ? String(value) : value) };
  }

  async function execute(body, expectedResults) {
    const response = await fetchImpl(endpoint, {
      method: 'POST', headers, body: JSON.stringify(body),
      redirect: 'error', signal: AbortSignal.timeout(8000),
    });
    const result = await response.json().catch(() => null);
    if (!response.ok || !result?.success || !Array.isArray(result.result) ||
        result.result.length !== expectedResults || result.result.some(row => !row?.success)) {
      const details = [...(Array.isArray(result?.errors) ? result.errors.map(error => error?.message) : []),
        ...(Array.isArray(result?.result) ? result.result.map(row => row?.error) : [])];
      const duplicate = details.some(detail => typeof detail === 'string' &&
        /UNIQUE constraint failed: (creators\.email|channels\.slug)\b/.test(detail));
      throw new D1QueryError({ status: response.status, duplicate });
    }
    return result.result;
  }

  return {
    async query(sql, params) {
      const [result] = await execute(statement(sql, params), 1);
      return result.results || [];
    },
    async batch(statements) {
      if (!statements.length) return [];
      return await execute({ batch: statements.map(({ sql, params }) => statement(sql, params)) }, statements.length);
    },
  };
}
