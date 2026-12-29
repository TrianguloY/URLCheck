// SPDX-License-Identifier: CC-BY-4.0

export const MAX_URL_LENGTH: number = 16384;

export class UrlInspection {
  scheme: string = '';
  host: string = '';
  port: string = '';
  path: string = '';
  query: string = '';
  fragment: string = '';
  hasQuery: boolean = false;
  hasFragment: boolean = false;
  passesFormatCheck: boolean = false;
  warnings: string[] = [];
  cleanUrl: string = '';
  removedCount: number = 0;
  cleanupNote: string = '';
}

const TRACKERS: string[] = [
  'utm_source', 'utm_medium', 'utm_campaign', 'utm_id', 'utm_term', 'utm_content',
  'utm_source_platform', 'utm_creative_format', 'utm_marketing_tactic',
  'fbclid', 'gclid', 'dclid', 'gbraid', 'wbraid', 'msclkid', 'twclid', 'ttclid',
  'igshid', 'mc_cid', 'mc_eid', 'yclid', '_ga', '_gl'
];

const PROTECTED_KEYS: string[] = [
  'sig', 'signature', 'sign', 'signed', 'hmac', 'hash', 'mac', 'policy', 'expires',
  'expiry', 'expiration', 'token', 'jwt', 'auth', 'authorization', 'access_token',
  'key-pair-id', 'keypairid', 'awsaccesskeyid', 'googleaccessid', 'ossaccesskeyid',
  'hdnea', 'hdnts', 'auth_key', 'oauth_signature', 'oauth_token', 's', 'h'
];

function denied(result: UrlInspection, warning: string): UrlInspection {
  result.warnings.push(warning);
  result.cleanupNote = 'URL left unchanged: check its format first.';
  return result;
}

function isIPv4(host: string): boolean {
  const parts: string[] = host.split('.');
  return parts.length === 4 && parts.every((part: string): boolean => {
    return /^(0|[1-9][0-9]{0,2})$/.test(part) && Number(part) <= 255;
  });
}

function isIPv6(address: string): boolean {
  // A final dotted IPv4 address occupies two 16-bit groups.
  let body: string = address;
  if (body.includes('.')) {
    const lastColon: number = body.lastIndexOf(':');
    if (lastColon < 0 || !isIPv4(body.substring(lastColon + 1))) {
      return false;
    }
    body = body.substring(0, lastColon + 1) + '0:0';
  }
  const halves: string[] = body.split('::');
  if (halves.length > 2) {
    return false;
  }
  const groups: string[] = [];
  for (const half of halves) {
    if (half.length > 0) {
      groups.push(...half.split(':'));
    }
  }
  return groups.every((group: string): boolean => /^[a-f0-9]{1,4}$/i.test(group)) &&
    (halves.length === 2 ? groups.length < 8 : groups.length === 8);
}

function checkAuthority(authority: string, result: UrlInspection): string {
  let endpoint: string = authority;
  const lastAt: number = endpoint.lastIndexOf('@');
  if (lastAt >= 0) {
    endpoint = endpoint.substring(lastAt + 1);
  }

  let portSpec: string = '';
  if (endpoint.startsWith('[')) {
    const end: number = endpoint.indexOf(']');
    if (end < 0 || !isIPv6(endpoint.substring(1, end))) {
      return 'Invalid or unsupported bracketed IP address.';
    }
    result.host = endpoint.substring(0, end + 1);
    portSpec = endpoint.substring(end + 1);
    result.warnings.push('The host is an IP address, not a domain name. Verify the destination.');
  } else {
    const colon: number = endpoint.indexOf(':');
    result.host = colon < 0 ? endpoint : endpoint.substring(0, colon);
    portSpec = colon < 0 ? '' : endpoint.substring(colon);
    const normalized: string = result.host.toLowerCase();
    const name: string = normalized.endsWith('.') ? normalized.slice(0, -1) : normalized;
    const labels: string[] = name.split('.');
    const finalLabel: string = labels[labels.length - 1];
    if (name.length > 253 || !labels.every((label: string): boolean => {
      return /^[a-z0-9](?:[a-z0-9-]{0,61}[a-z0-9])?$/.test(label);
    })) {
      return 'Invalid host. Use a plain ASCII hostname, a standard IP address, or a Punycode domain.';
    }
    // Block browser-dependent numeric hosts instead of silently resolving them as IPv4.
    if (/^(?:[0-9]+|0x[0-9a-f]*)$/.test(finalLabel)) {
      if (name !== normalized || !isIPv4(name)) {
        return 'Ambiguous or invalid numeric hostname.';
      }
      result.warnings.push('The host is an IP address, not a domain name. Verify the destination.');
    }
    if (labels.some((label: string): boolean => label.startsWith('xn--'))) {
      result.warnings.push('The host contains a Punycode-style label. Its encoding is not checked, ' +
        'and the name may resemble another domain.');
    }
    if (labels.length === 1 || name.endsWith('.local') || name.endsWith('.localhost')) {
      result.warnings.push('This hostname may identify a local service. Verify the destination.');
    }
    if (name !== normalized) {
      result.warnings.push('The hostname has a trailing dot. Compare the whole hostname before opening.');
    }
  }

  if (portSpec.length > 0) {
    if (!/^:[0-9]{1,5}$/.test(portSpec) || Number(portSpec.substring(1)) < 1 ||
      Number(portSpec.substring(1)) > 65535) {
      return 'Invalid port. Use a number between 1 and 65535.';
    }
    result.port = portSpec.substring(1);
  }
  if (lastAt >= 0) {
    return 'The URL contains user information before @. Opening and cleaning are disabled.';
  }
  return '';
}

function protectKey(name: string): boolean {
  return PROTECTED_KEYS.includes(name) || /(?:^|[-_])(?:signature|token|signed|hmac)(?:$|[-_])/.test(name) ||
    /^(?:x-amz-|x-goog-|x-oss-|q-sign-|q-key-|q-ak$)/.test(name);
}

function previewCleanup(raw: string, queryAt: number, fragmentAt: number, result: UrlInspection): void {
  if (!result.hasQuery || result.query.length === 0) {
    result.cleanupNote = 'No query parameters to remove.';
    return;
  }
  if (result.query.includes(';')) {
    result.cleanupNote = 'URL left unchanged: a semicolon may be used as a query separator.';
    return;
  }
  if (/(?:^|[\/;])(?:__token__|sig(?:nature)?|hdnea|hdnts|auth_key)=/i.test(result.path)) {
    result.cleanupNote = 'URL left unchanged: the path may contain a signature or access token.';
    return;
  }

  const keep: string[] = [];
  let removed: number = 0;
  for (const field of result.query.split('&')) {
    const equals: number = field.indexOf('=');
    const key: string = equals < 0 ? field : field.substring(0, equals);
    let name: string = '';
    try {
      name = decodeURIComponent(key.replace(/\+/g, ' ')).toLowerCase();
    } catch (_error) {
      result.cleanupNote = 'URL left unchanged: a query parameter name could not be decoded.';
      return;
    }
    if (protectKey(name)) {
      result.cleanupNote = 'URL left unchanged: the query may contain a signature or access token.';
      return;
    }
    if (TRACKERS.includes(name)) {
      removed++;
    } else {
      keep.push(field);
    }
  }

  if (removed === 0) {
    result.cleanupNote = 'No known tracking parameters found.';
    return;
  }
  // Do not round-trip retained fields through a URL serializer or query map.
  const suffix: string = fragmentAt < 0 ? '' : raw.substring(fragmentAt);
  result.cleanUrl = raw.substring(0, queryAt) + (keep.length > 0 ? '?' + keep.join('&') : '') + suffix;
  result.removedCount = removed;
  result.cleanupNote = 'Preview: ' + removed + ' known tracking parameter(s) can be removed.';
}

/** Offline HTTP(S) format screening, not IDNA validation or a reachability check. Never normalizes the input. */
export function inspectUrl(raw: string): UrlInspection {
  const result: UrlInspection = new UrlInspection();
  result.cleanUrl = raw;
  if (raw.length === 0) {
    return result;
  }
  if (raw.length > MAX_URL_LENGTH) {
    return denied(result, 'URL exceeds the 16,384-character limit.');
  }
  const schemeMatch: RegExpMatchArray | null = raw.match(/^([a-z][a-z0-9+.-]*):/i);
  if (schemeMatch === null) {
    return denied(result, 'An absolute URL with a scheme such as https:// is required.');
  }
  result.scheme = schemeMatch[1];
  const scheme: string = result.scheme.toLowerCase();
  if (scheme !== 'https' && scheme !== 'http') {
    return denied(result, 'Unsupported scheme. Only HTTP and HTTPS can be opened or cleaned.');
  }
  if (scheme === 'http') {
    result.warnings.push('HTTP does not encrypt the connection. Avoid sending sensitive information.');
  }
  // Avoid platform-dependent parsing of raw whitespace, non-ASCII, backslashes and delimiters.
  if (/[^\x21-\x7e]|[\\"<>`{}|^]/.test(raw) || /%(?![0-9a-f]{2})/i.test(raw)) {
    return denied(result, 'URL contains an unescaped character, ambiguous separator, or malformed percent encoding.');
  }
  const start: number = schemeMatch[0].length;
  if (raw.substring(start, start + 2) !== '//') {
    return denied(result, 'HTTP and HTTPS URLs must include // before the host.');
  }

  const rest: string = raw.substring(start + 2);
  const endAuthority: number = rest.search(/[/?#]/);
  const authority: string = endAuthority < 0 ? rest : rest.substring(0, endAuthority);
  const pathStart: number = start + 2 + authority.length;
  const fragmentAt: number = raw.indexOf('#', pathStart);
  const queryCandidate: number = raw.indexOf('?', pathStart);
  const queryAt: number = fragmentAt >= 0 && queryCandidate > fragmentAt ? -1 : queryCandidate;
  const end: number = fragmentAt < 0 ? raw.length : fragmentAt;
  result.hasFragment = fragmentAt >= 0;
  result.hasQuery = queryAt >= 0;
  result.path = raw.substring(pathStart, result.hasQuery ? queryAt : end);
  result.query = result.hasQuery ? raw.substring(queryAt + 1, end) : '';
  result.fragment = result.hasFragment ? raw.substring(fragmentAt + 1) : '';

  const issue: string = checkAuthority(authority, result);
  if (issue.length > 0) {
    return denied(result, issue);
  }
  result.passesFormatCheck = true;
  previewCleanup(raw, queryAt, fragmentAt, result);
  return result;
}

/** Screen one shared HTTP(S) candidate for editing; this does not authorize opening it. */
export function sharedUrl(text: string): string {
  if (text.length > MAX_URL_LENGTH) {
    return '';
  }
  const candidate: string = text.replace(/^[\t\r\n ]+|[\t\r\n ]+$/g, '');
  return inspectUrl(candidate).passesFormatCheck ? candidate : '';
}
