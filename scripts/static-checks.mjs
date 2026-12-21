#!/usr/bin/env node
import assert from 'node:assert/strict';
import { execFileSync } from 'node:child_process';
import fs from 'node:fs';
import path from 'node:path';
import test from 'node:test';
import { fileURLToPath } from 'node:url';

const ROOT = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '..');

function walkFiles(dir, ext) {
  const results = [];
  for (const entry of fs.readdirSync(dir, { withFileTypes: true })) {
    const full = path.join(dir, entry.name);
    if (entry.isDirectory()) {
      results.push(...walkFiles(full, ext));
    } else if (!ext || entry.name.endsWith(ext)) {
      results.push(full);
    }
  }
  return results;
}

test('Firebase and Node JSON configuration files are valid JSON', () => {
  const jsonFiles = [
    '.firebaserc',
    'firebase.json',
    'firestore.indexes.json',
    'package.json',
    'functions/package.json',
  ];
  for (const rel of jsonFiles) {
    const content = fs.readFileSync(path.join(ROOT, rel), 'utf8');
    const parsed = JSON.parse(content);
    assert.ok(parsed && typeof parsed === 'object', `${rel} should parse to an object`);
  }

  const indexes = JSON.parse(
    fs.readFileSync(path.join(ROOT, 'firestore.indexes.json'), 'utf8'),
  );
  assert.ok(Array.isArray(indexes.indexes), 'firestore.indexes.json must have indexes array');
  assert.ok(
    indexes.indexes.some(
      (idx) =>
        idx.collectionGroup === 'orders' &&
        idx.fields.some((f) => f.fieldPath === 'userId') &&
        idx.fields.some((f) => f.fieldPath === 'placedAt'),
    ),
    'orders composite index (userId, placedAt) must exist',
  );
  assert.ok(
    indexes.indexes.some(
      (idx) =>
        idx.collectionGroup === 'orders' &&
        idx.fields.some((f) => f.fieldPath === 'status') &&
        idx.fields.some((f) => f.fieldPath === 'placedAt'),
    ),
    'orders composite index (status, placedAt) must exist',
  );
});

test('Provisioning and Cloud Function scripts pass Node syntax check', () => {
  for (const script of [
    'scripts/seed-menu.js',
    'scripts/seed-users.js',
    'functions/index.js',
  ]) {
    execFileSync(process.execPath, ['--check', path.join(ROOT, script)], {
      stdio: 'pipe',
    });
  }
});

test('All non-comment asset paths referenced in Dart code and seed script exist on disk', () => {
  const dartFiles = walkFiles(path.join(ROOT, 'lib'), '.dart');
  const missing = [];

  for (const file of dartFiles) {
    const lines = fs.readFileSync(file, 'utf8').split('\n');
    for (let i = 0; i < lines.length; i += 1) {
      const line = lines[i];
      if (line.trim().startsWith('//')) continue;
      if (line.includes('hintText:')) continue;
      const matches = line.matchAll(/['"](assets\/[^'"]+)['"]/g);
      for (const m of matches) {
        const assetPath = m[1];
        if (!fs.existsSync(path.join(ROOT, assetPath))) {
          missing.push(`${path.relative(ROOT, file)}:${i + 1} -> ${assetPath}`);
        }
      }
    }
  }

  const seedMenu = fs.readFileSync(path.join(ROOT, 'scripts/seed-menu.js'), 'utf8');
  for (const m of seedMenu.matchAll(/['"](assets\/[^'"]+)['"]/g)) {
    const assetPath = m[1];
    if (!fs.existsSync(path.join(ROOT, assetPath))) {
      missing.push(`scripts/seed-menu.js -> ${assetPath}`);
    }
  }

  assert.deepEqual(missing, [], `Missing assets:\n${missing.join('\n')}`);
});

test('Firestore rules cover all collections and enforce critical security guards', () => {
  const rules = fs.readFileSync(path.join(ROOT, 'firestore.rules'), 'utf8');
  assert.match(rules, /rules_version\s*=\s*'2'/);
  assert.match(rules, /match\s+\/menu_items\/\{itemId\}/);
  assert.match(rules, /match\s+\/users\/\{userId\}/);
  assert.match(rules, /match\s+\/orders\/\{orderId\}/);
  assert.match(rules, /match\s+\/feedback\/\{feedbackId\}/);
  assert.match(rules, /match\s+\/support_tickets\/\{ticketId\}/);
  assert.match(rules, /request\.resource\.data\.role\s*==\s*'student'/);
  assert.match(rules, /request\.resource\.data\.role\s*==\s*resource\.data\.role/);
  assert.match(rules, /request\.resource\.data\.status\s*==\s*'placed'/);
  assert.match(rules, /resource\.data\.status\s*==\s*'placed'/);
});

test('Dart test suite files exist and define main()', () => {
  const expectedTests = [
    'test/widget_test.dart',
    'test/local_database_test.dart',
    'test/data_sync_test.dart',
  ];
  for (const rel of expectedTests) {
    const full = path.join(ROOT, rel);
    assert.ok(fs.existsSync(full), `${rel} must exist`);
    const content = fs.readFileSync(full, 'utf8');
    assert.match(content, /\bvoid\s+main\s*\(/, `${rel} must define main()`);
  }
});
