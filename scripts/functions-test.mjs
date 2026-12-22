#!/usr/bin/env node
import assert from 'node:assert/strict';
import Module, { createRequire } from 'node:module';
import path from 'node:path';
import test from 'node:test';
import { fileURLToPath } from 'node:url';

const ROOT = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '..');
const require = createRequire(import.meta.url);

class MockHttpsError extends Error {
  constructor(code, message) {
    super(message);
    this.code = code;
  }
}

function loadFunctionsWithMocks(state) {
  const fnPath = require.resolve(path.join(ROOT, 'functions', 'index.js'));

  const docRef = (collection, id) => {
    const resolvedId = id || `auto_${++state.autoId}`;
    return {
      collection,
      id: resolvedId,
      async get() {
        const data = state.db[collection]?.[resolvedId];
        return {
          exists: data !== undefined,
          data: () => data,
        };
      },
    };
  };

  const mockDb = {
    collection(collection) {
      return {
        doc(id) {
          return docRef(collection, id);
        },
      };
    },
    async runTransaction(fn) {
      let wrote = false;
      const pendingOps = [];
      const txn = {
        async get(ref) {
          if (wrote) {
            throw new Error(
              'Firestore transactions require all reads to be executed before all writes.',
            );
          }
          const data = state.db[ref.collection]?.[ref.id];
          return {
            exists: data !== undefined,
            data: () => data,
          };
        },
        set(ref, data, opts) {
          wrote = true;
          pendingOps.push({ type: 'set', ref, data, opts });
        },
        update(ref, data) {
          wrote = true;
          pendingOps.push({ type: 'update', ref, data });
        },
      };
      const result = await fn(txn);
      for (const op of pendingOps) {
        state.db[op.ref.collection] ??= {};
        if (op.type === 'set') {
          state.db[op.ref.collection][op.ref.id] = op.opts?.merge
            ? { ...(state.db[op.ref.collection][op.ref.id] || {}), ...op.data }
            : { ...op.data };
        } else if (op.type === 'update') {
          const cur = { ...(state.db[op.ref.collection][op.ref.id] || {}) };
          for (const [k, v] of Object.entries(op.data)) {
            if (v && v.__increment !== undefined) {
              cur[k] = Number(cur[k] || 0) + v.__increment;
            } else {
              cur[k] = v;
            }
          }
          state.db[op.ref.collection][op.ref.id] = cur;
        }
      }
      return result;
    },
  };

  const mocks = {
    'firebase-admin': {
      initializeApp() {},
      firestore: Object.assign(() => mockDb, {
        FieldValue: {
          increment: (n) => ({ __increment: n }),
        },
        Timestamp: {
          now: () => ({ toDate: () => new Date('2026-12-22T06:30:00Z') }),
        },
      }),
      auth: () => ({
        async getUserByEmail(email) {
          if (state.authUsers[email]) return state.authUsers[email];
          const err = new Error('User not found');
          err.code = 'auth/user-not-found';
          throw err;
        },
        async setCustomUserClaims(uid, claims) {
          state.claimsCalls.push({ uid, claims });
        },
      }),
      messaging: () => ({
        async send(msg) {
          state.fcmMessages.push(msg);
        },
      }),
    },
    'firebase-functions/v2/https': {
      onCall: (handler) => handler,
      HttpsError: MockHttpsError,
    },
    'firebase-functions/v2/firestore': {
      onDocumentUpdated: (_path, handler) => handler,
      onDocumentWritten: (_path, handler) => handler,
    },
    'firebase-functions/v2/identity': {
      beforeUserCreated: (handler) => handler,
    },
  };

  const originalLoad = Module._load;
  Module._load = function patchedLoad(request, parent, isMain) {
    if (Object.hasOwn(mocks, request)) {
      return mocks[request];
    }
    return originalLoad.call(this, request, parent, isMain);
  };
  delete require.cache[fnPath];

  try {
    return require(fnPath);
  } finally {
    Module._load = originalLoad;
    delete require.cache[fnPath];
  }
}

function makeState(overrides = {}) {
  return {
    autoId: 0,
    authUsers: {},
    claimsCalls: [],
    fcmMessages: [],
    db: {
      menu_items: {
        biriyani: { name: 'Chicken Biriyani', price: 150, available: true, timesOrdered: 2 },
        dosa: { name: 'Dosa', price: 70, available: true, timesOrdered: 5 },
        soldout: { name: 'Sold Out', price: 50, available: false, timesOrdered: 0 },
      },
      users: {
        u1: { role: 'student', fcmToken: 'tok_123' },
      },
      counters: {},
      orders: {},
    },
    ...overrides,
  };
}

test('CF-01: enforceStudentEmailDomain blocks non-TCE email domains', async () => {
  const fn = loadFunctionsWithMocks(makeState());
  await assert.rejects(
    () => fn.enforceStudentEmailDomain({ data: { email: 'intruder@gmail.com' } }),
    (err) => err.code === 'permission-denied',
  );
  await fn.enforceStudentEmailDomain({ data: { email: 'new@student.tce.edu' } });
});

test('CF-02: enforceStudentEmailDomain blocks duplicate existing email', async () => {
  const state = makeState({
    authUsers: { 'alice@student.tce.edu': { uid: 'existing-uid' } },
  });
  const fn = loadFunctionsWithMocks(state);
  await assert.rejects(
    () => fn.enforceStudentEmailDomain({ data: { email: 'ALICE@student.tce.edu' } }),
    (err) => err.code === 'already-exists',
  );
});

test('CF-03: syncUserRoleClaim updates claims only when role changes', async () => {
  const state = makeState();
  const fn = loadFunctionsWithMocks(state);

  await fn.syncUserRoleClaim({
    params: { userId: 'u1' },
    data: {
      before: { data: () => ({ role: 'student', fcmToken: 'old' }) },
      after: { data: () => ({ role: 'student', fcmToken: 'new' }) },
    },
  });
  assert.equal(state.claimsCalls.length, 0);

  await fn.syncUserRoleClaim({
    params: { userId: 'u1' },
    data: {
      before: { data: () => ({ role: 'student' }) },
      after: { data: () => ({ role: 'staff' }) },
    },
  });
  assert.deepEqual(state.claimsCalls, [{ uid: 'u1', claims: { role: 'staff' } }]);
});

test('CF-04: createVerifiedOrder reads before writes, combines duplicates, ignores client price', async () => {
  const state = makeState();
  const fn = loadFunctionsWithMocks(state);

  const saved = await fn.createVerifiedOrder({
    auth: { uid: 'u1', token: { email: 'u1@student.tce.edu' } },
    data: {
      paymentMethod: 'upi',
      items: [
        { docId: 'biriyani', quantity: 1, unitPrice: 1 },
        { docId: 'biriyani', quantity: 1, unitPrice: 1 },
        { docId: 'dosa', quantity: 2, unitPrice: 1 },
      ],
    },
  });

  // 2 * 150 + 2 * 70 = 440 (ignores client unitPrice: 1)
  assert.equal(saved.total, 440);
  assert.equal(saved.status, 'placed');
  assert.equal(saved.items.length, 2);
  assert.equal(state.db.menu_items.biriyani.timesOrdered, 4);
  assert.equal(state.db.menu_items.dosa.timesOrdered, 7);
  assert.match(saved.displayId, /^#TCE-\d{4}-001$/);
  assert.match(saved.pickupCode, /^\d{4}$/);

  await assert.rejects(
    () =>
      fn.createVerifiedOrder({
        auth: { uid: 'u1', token: { email: 'u1@student.tce.edu' } },
        data: { paymentMethod: 'upi', items: [{ docId: 'soldout', quantity: 1 }] },
      }),
    (err) => err.code === 'failed-precondition',
  );
});

test('CF-05: notifyOrderStatusChange sends FCM only on status transitions', async () => {
  const state = makeState();
  const fn = loadFunctionsWithMocks(state);

  await fn.notifyOrderStatusChange({
    params: { orderId: 'o1' },
    data: {
      before: { data: () => ({ status: 'placed', userId: 'u1', displayId: '#TCE-1' }) },
      after: { data: () => ({ status: 'placed', userId: 'u1', displayId: '#TCE-1' }) },
    },
  });
  assert.equal(state.fcmMessages.length, 0);

  await fn.notifyOrderStatusChange({
    params: { orderId: 'o1' },
    data: {
      before: { data: () => ({ status: 'placed', userId: 'u1', displayId: '#TCE-1' }) },
      after: { data: () => ({ status: 'ready', userId: 'u1', displayId: '#TCE-1' }) },
    },
  });
  assert.equal(state.fcmMessages.length, 1);
  assert.equal(state.fcmMessages[0].token, 'tok_123');
  assert.equal(state.fcmMessages[0].notification.title, 'Order Ready for Pickup!');
});
