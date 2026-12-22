'use strict';

const { onCall, HttpsError } = require('firebase-functions/v2/https');
const {
  onDocumentUpdated,
  onDocumentWritten,
} = require('firebase-functions/v2/firestore');
const { beforeUserCreated } = require('firebase-functions/v2/identity');
const admin = require('firebase-admin');

admin.initializeApp();
const db = admin.firestore();

const ALLOWED_STUDENT_DOMAIN = '@student.tce.edu';

/**
 * Blocks self-signup for non-student email domains at the Auth layer
 * (requires Firebase Auth with Identity Platform enabled).
 * Staff and admin accounts provisioned via Admin SDK bypass this gate.
 */
exports.enforceStudentEmailDomain = beforeUserCreated(async (event) => {
  const email = (event.data?.email || '').trim().toLowerCase();
  if (!email.endsWith(ALLOWED_STUDENT_DOMAIN)) {
    throw new HttpsError(
      'permission-denied',
      `Only ${ALLOWED_STUDENT_DOMAIN} accounts can self-register.`,
    );
  }

  // Defense-in-depth: prevent creating a second Auth account for an email that
  // already exists under another provider (e.g. Google vs Email/Password).
  try {
    await admin.auth().getUserByEmail(email);
    throw new HttpsError(
      'already-exists',
      'An account already exists for this email. Sign in with your existing method.',
    );
  } catch (error) {
    if (error instanceof HttpsError) throw error;
    if (error?.code !== 'auth/user-not-found') throw error;
  }
});

/**
 * Mirrors `users/{uid}.role` into Firebase Auth Custom Claims so Firestore
 * rules can verify `request.auth.token.role` without extra `get()` reads.
 */
exports.syncUserRoleClaim = onDocumentWritten('users/{userId}', async (event) => {
  const after = event.data?.after?.data();
  const uid = event.params.userId;
  if (!after) return;

  const role = ['student', 'staff', 'admin'].includes(after.role)
    ? after.role
    : 'student';
  await admin.auth().setCustomUserClaims(uid, { role });
});

/**
 * Authoritative server-side order creation:
 * - Verifies every item against `menu_items` (price and `available == true`).
 * - Recomputes `total` on the server (never trusting client prices).
 * - Assigns an atomic daily sequential displayId `#TCE-YYYYMMDD-NNN`.
 * - Increments `timesOrdered` on purchased menu items.
 */
exports.createVerifiedOrder = onCall(async (request) => {
  if (!request.auth) {
    throw new HttpsError('unauthenticated', 'Sign in to place an order.');
  }

  const rawItems = request.data?.items;
  if (!Array.isArray(rawItems) || rawItems.length === 0 || rawItems.length > 50) {
    throw new HttpsError('invalid-argument', 'Order must contain 1 to 50 items.');
  }

  const paymentMethod = String(request.data?.paymentMethod || 'upi');
  const allowedMethods = new Set(['upi', 'card', 'netBanking']);
  if (!allowedMethods.has(paymentMethod)) {
    throw new HttpsError('invalid-argument', 'Unsupported payment method.');
  }

  const uid = request.auth.uid;
  const email = request.auth.token.email || null;
  const today = new Date().toISOString().slice(0, 10).replace(/-/g, '');
  const counterRef = db.collection('counters').doc(`orders_${today}`);
  const orderRef = db.collection('orders').doc();

  const savedOrder = await db.runTransaction(async (txn) => {
    const verifiedItems = [];
    let total = 0;

    for (const entry of rawItems) {
      const docId = typeof entry?.docId === 'string' ? entry.docId.trim() : '';
      const quantity = Number.isInteger(entry?.quantity) ? entry.quantity : 0;
      if (!docId || quantity <= 0 || quantity > 50) {
        throw new HttpsError('invalid-argument', 'Invalid item or quantity.');
      }

      const menuRef = db.collection('menu_items').doc(docId);
      const menuSnap = await txn.get(menuRef);
      if (!menuSnap.exists) {
        throw new HttpsError('not-found', `Menu item ${docId} no longer exists.`);
      }

      const menuData = menuSnap.data();
      if (menuData.available === false) {
        throw new HttpsError(
          'failed-precondition',
          `${menuData.name} is currently unavailable.`,
        );
      }

      const unitPrice = Number(menuData.price);
      if (!Number.isFinite(unitPrice) || unitPrice <= 0) {
        throw new HttpsError('failed-precondition', 'Invalid item price.');
      }

      total += unitPrice * quantity;
      verifiedItems.push({
        docId,
        name: String(menuData.name || ''),
        quantity,
        unitPrice,
      });

      txn.update(menuRef, {
        timesOrdered: admin.firestore.FieldValue.increment(quantity),
      });
    }

    const counterSnap = await txn.get(counterRef);
    const nextSeq = (counterSnap.exists ? Number(counterSnap.data().seq || 0) : 0) + 1;
    txn.set(counterRef, { seq: nextSeq }, { merge: true });

    const displayId = `#TCE-${today.slice(4)}-${String(nextSeq).padStart(3, '0')}`;
    const pickupCode = String(1000 + Math.floor(Math.random() * 9000));
    const placedAt = admin.firestore.Timestamp.now();

    const docData = {
      displayId,
      pickupCode,
      total,
      status: 'placed',
      paymentMethod,
      paymentStatus: 'pending_gateway',
      placedAt,
      userId: uid,
      ...(email ? { userEmail: email } : {}),
      items: verifiedItems,
    };

    txn.set(orderRef, docData);
    return { docId: orderRef.id, ...docData };
  });

  return savedOrder;
});

/**
 * Sends a push notification to the student when staff updates order status.
 */
exports.notifyOrderStatusChange = onDocumentUpdated(
  'orders/{orderId}',
  async (event) => {
    const before = event.data?.before?.data();
    const after = event.data?.after?.data();
    if (!before || !after || before.status === after.status) return;

    const userId = after.userId;
    if (!userId) return;

    const userSnap = await db.collection('users').doc(userId).get();
    const fcmToken = userSnap.data()?.fcmToken;
    if (!fcmToken) return;

    const titles = {
      preparing: 'Order Being Prepared',
      ready: 'Order Ready for Pickup!',
      completed: 'Order Completed',
      cancelled: 'Order Cancelled',
    };
    const title = titles[after.status];
    if (!title) return;

    await admin.messaging().send({
      token: fcmToken,
      notification: {
        title,
        body: `Order ${after.displayId || event.params.orderId} is now ${after.status}.`,
      },
      data: {
        orderId: event.params.orderId,
        status: String(after.status),
      },
    });
  },
);
