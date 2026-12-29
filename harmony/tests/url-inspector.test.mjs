// SPDX-License-Identifier: CC-BY-4.0

import assert from 'node:assert/strict';
import { readFile } from 'node:fs/promises';
import { stripTypeScriptTypes } from 'node:module';
import { test } from 'node:test';

// Exercise the exact ArkTS source used in the HAP. ArkUI and SDK integration are compiled separately.
const model = '../entry/src/main/ets/model/UrlInspector.ets';
const source = await readFile(new URL(model, import.meta.url), 'utf8');
const js = stripTypeScriptTypes(source);
const { inspectUrl, MAX_URL_LENGTH, sharedUrl } = await import(`data:text/javascript,${encodeURIComponent(js)}`);

test('returns raw structured data without URL serializer normalization', () => {
  const raw = 'HTTPS://EXAMPLE.org:08443/a%2fb//?Foo=A%2bB&Foo=zwe%69#part?still=fragment';
  const result = inspectUrl(raw);
  assert.equal(result.passesFormatCheck, true);
  assert.deepEqual(
    [result.scheme, result.host, result.port, result.path, result.query, result.fragment],
    ['HTTPS', 'EXAMPLE.org', '08443', '/a%2fb//', 'Foo=A%2bB&Foo=zwe%69', 'part?still=fragment'],
  );
  assert.equal(result.cleanUrl, raw);
});

test('distinguishes absent, empty and fragment-contained query markers', () => {
  const fragmentOnly = inspectUrl('https://example.org#?fbclid=keep');
  assert.equal(fragmentOnly.hasQuery, false);
  assert.equal(fragmentOnly.fragment, '?fbclid=keep');
  const empty = inspectUrl('https://example.org?#');
  assert.equal(empty.hasQuery, true);
  assert.equal(empty.query, '');
  assert.equal(empty.hasFragment, true);
  assert.equal(empty.fragment, '');
  assert.equal(empty.cleanUrl, 'https://example.org?#');
});

test('removes only exact known names, including percent-encoded names and duplicates', () => {
  const raw = 'HTTPS://Example.org/p?x=1&%75TM_SOURCE=ad&x=%2b+%20&&fbclid&fbclid=2&not_utm_source=&x=a=b#x?fbclid=z';
  const result = inspectUrl(raw);
  assert.equal(result.removedCount, 3);
  assert.equal(result.cleanUrl, 'HTTPS://Example.org/p?x=1&x=%2b+%20&&not_utm_source=&x=a=b#x?fbclid=z');
  assert.equal(inspectUrl(result.cleanUrl).removedCount, 0);
});

test('removes an empty tracker-only query but retains surviving empty fields', () => {
  assert.equal(inspectUrl('https://example.org?gclid#').cleanUrl, 'https://example.org#');
  assert.equal(inspectUrl('https://example.org?gclid&').cleanUrl, 'https://example.org?');
  assert.equal(inspectUrl('https://example.org?&gclid&&r').cleanUrl, 'https://example.org?&&r');
});

const protectedQueries = [
  'X-Amz-Credential=s3', 'x-Goog-Signature=abc', 'OSSAccessKeyId=k', 'Signature=abc',
  '%73%69%67=xyz', 'Key-Pair-Id=xyz', 'sv=2024&sig=xyz', 'access_token=xyz', 'OAuth_Signature=xyz',
  'q-sign-algorithm=sha1', 'auth_key=xyz', 'my-signature-value=xyz', 'x-oss-signature=abc',
];
for (const query of protectedQueries) {
  test(`does not rewrite a possible signed URL: ${query}`, () => {
    const raw = `https://example.org/file?utm_source=x&${query}&gclid=y#fragment`;
    const result = inspectUrl(raw);
    assert.equal(result.passesFormatCheck, true);
    assert.equal(result.removedCount, 0);
    assert.equal(result.cleanUrl, raw);
    assert.match(result.cleanupNote, /signature or access token/);
  });
}

for (const [raw, note] of [
  ['https://example.org/hdnts=abc/file?utm_source=x', /path may contain/],
  ['https://example.org?fbclid=x;a=1', /semicolon/],
  ['https://example.org?%FF=x&fbclid=z', /could not be decoded/],
]) {
  test(`leaves unconventional URL unchanged: ${raw}`, () => {
    const result = inspectUrl(raw);
    assert.equal(result.passesFormatCheck, true);
    assert.equal(result.removedCount, 0);
    assert.equal(result.cleanUrl, raw);
    assert.match(result.cleanupNote, note);
  });
}

const blocked = [
  '', 'example.org', '//example.org', 'https:/example.org', 'https:///example.org', 'https://',
  'javascript:alert(0)', 'data:text/plain,text', 'file:///tmp/data', 'ftp://example.org',
  'https://first.example@second.example/?gclid=1', 'https://a\\b.example/', 'https://%65xample.org/',
  'https://example.org:99999/', 'https://example.org:0/', 'https://example.org:/',
  'https://example.org/?gclid=x%1', 'https://example.org/?gclid=x y', ' https://example.org/',
  'https://example.org\n/', 'https://例.example/', 'https://example.org/\u202etest',
  'https://-foo.example/', 'https://example..org/', 'https://0177.0.0.1/', 'https://127.1/',
  'https://0x7f000001/', 'https://example.123/', 'https://[2001::db8::1]/',
  'https://[1:2:3:4:5:6:7:8::]/', 'https://[1:2:3:4:5:6:7]/', 'https://[fe80::1%25eth0]/',
  'https://[::ffff:192.0.02.1]/', 'https://[::]suffix/',
];
for (const raw of blocked) {
  test(`fails the format check and skips cleanup for: ${JSON.stringify(raw)}`, () => {
    const result = inspectUrl(raw);
    assert.equal(result.passesFormatCheck, false);
    assert.equal(result.removedCount, 0);
    assert.equal(result.cleanUrl, raw);
  });
}

test('explains plain HTTP, punycode, IP, and local host cases without reputation lookup', () => {
  const flags = [
    ['http://example.org', /does not encrypt/], ['https://xn--bcher-kva.example', /Punycode/],
    ['https://203.0.113.20', /IP address/], ['https://[::ffff:192.0.2.1]:443/p', /IP address/],
    ['https://[::1]', /IP address/], ['https://[1:2:3:4:5:6:7:8]', /IP address/],
    ['https://machine.local', /local service/], ['https://Example.ORG.', /trailing dot/],
  ];
  for (const [raw, expected] of flags) {
    const result = inspectUrl(raw);
    assert.equal(result.passesFormatCheck, true, raw);
    assert.match(result.warnings.join(' '), expected);
    assert.equal(new URL('https://' + result.host).hostname, new URL(raw).hostname);
  }
});

test('checks the exact size limit', () => {
  const prefix = 'https://example.org/';
  const atLimit = prefix + 'a'.repeat(MAX_URL_LENGTH - prefix.length);
  assert.equal(inspectUrl(atLimit).passesFormatCheck, true);
  assert.equal(inspectUrl(atLimit + 'a').passesFormatCheck, false);
  assert.equal(sharedUrl(atLimit), atLimit);
  assert.equal(sharedUrl(atLimit + 'a'), '');
});

test('share import accepts a single link but never extracts one from prose or reads a file', () => {
  assert.equal(sharedUrl(' \nHTTPS://example.org/x?x=1#f\t'), 'HTTPS://example.org/x?x=1#f');
  for (const text of ['see https://example.org', 'https://example.org\nhttps://another.example',
    'file:///data/shared/url.txt', 'javascript:alert(0)', 'https://example.org\u00a0end']) {
    assert.equal(sharedUrl(text), '');
  }
});

test('share import preserves the URL without normalizing or applying cleanup', () => {
  const raw = 'HTTPS://EXAMPLE.org:08443/a%2fb?utm_source=share&x=A%2bB#f';
  assert.equal(sharedUrl('\r\n' + raw + ' '), raw);
});

test('share import rejects HTTP(S) text that fails the supported format checks', () => {
  for (const raw of ['https://', 'http://?x=1', 'https:///path', 'https://example.org:0',
    'https://example.org:65536', 'https://user@example.org', 'https://example.org/%xx',
    'https://[::1', 'https://example.org\\@elsewhere.example']) {
    assert.equal(sharedUrl(raw), '', raw);
  }
});

test('a Punycode-shaped host can pass format screening even if a browser parser rejects it', () => {
  const raw = 'https://xn--a.example/';
  const result = inspectUrl(raw);
  assert.equal(result.passesFormatCheck, true);
  assert.equal(sharedUrl(raw), raw);
  assert.match(result.warnings.join(' '), /Punycode-style label\. Its encoding is not checked/);
  // Compare with Node's WHATWG parser, not the actual HarmonyOS handoff API.
  assert.throws(() => new URL(raw), { name: 'TypeError', code: 'ERR_INVALID_URL' });
});
