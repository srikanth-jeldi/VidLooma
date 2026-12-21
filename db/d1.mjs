const accountPattern = /^[a-f0-9]{32}$/i;
const databasePattern = /^[a-f0-9]{8}(?:-[a-f0-9]{4}){3}-[a-f0-9]{12}$/i;

export class D1QueryError extends Error {
  constructor({ status, kind = 'query', duplicate = false }) {
    super('Database request failed.');
    this.name = 'D1QueryError';
    this.status = status;
    this.kind = kind;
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
    let response;
    let result;
    const signal = AbortSignal.timeout(8000);
    try {
      response = await fetchImpl(endpoint, {
        method: 'POST', headers, body: JSON.stringify(body), redirect: 'error', signal,
      });
      result = await response.json().catch(error => {
        if (error instanceof SyntaxError) return null;
        throw error;
      });
    } catch {
      throw new D1QueryError({ status: response?.status, kind: signal.aborted ? 'timeout' : 'network' });
    }
    if (!response.ok || !result?.success || !Array.isArray(result.result) ||
        result.result.length !== expectedResults || result.result.some(row => !row?.success)) {
      const details = [...(Array.isArray(result?.errors) ? result.errors.map(error => error?.message) : []),
        ...(Array.isArray(result?.result) ? result.result.map(row => row?.error) : [])];
      const duplicate = details.some(detail => typeof detail === 'string' &&
        /UNIQUE constraint failed: (creators\.email|channels\.slug|viewers\.email)\b/.test(detail));
      let kind = 'query';
      if (response.status === 401 || response.status === 403) kind = 'authorization';
      else if (response.status === 429) kind = 'rate-limit';
      else if (response.status >= 500) kind = 'upstream';
      else if (details.some(detail => typeof detail === 'string' && /no such (table|column):/i.test(detail))) kind = 'schema';
      else if (response.ok && !result) kind = 'response';
      throw new D1QueryError({ status: response.status, kind, duplicate });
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
