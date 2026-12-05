import assert from 'node:assert/strict';
import { deleteApp, initializeApp } from 'firebase/app';
import {
  connectAuthEmulator,
  createUserWithEmailAndPassword,
  getAuth,
} from 'firebase/auth';
import {
  collection,
  connectFirestoreEmulator,
  deleteDoc,
  doc,
  getDocFromServer,
  getDocsFromServer,
  getFirestore,
  limit,
  orderBy,
  query,
  serverTimestamp,
  setDoc,
  where,
  writeBatch,
} from 'firebase/firestore';

const projectId = 'demo-vehiclelogbook';
const firestorePort = Number(process.env.VEHICLE_TEST_FIRESTORE_PORT ?? 8080);
const authPort = Number(process.env.VEHICLE_TEST_AUTH_PORT ?? 9099);
const root = `http://127.0.0.1:${firestorePort}/v1/projects/${projectId}/databases/(default)/documents`;
const secret = 'Emulator-only-vehicle-shifts';
const suffix = Date.now();
const clients = [];
async function client(name, role) {
  const app = initializeApp(
    { projectId, apiKey: 'vehicle-logbook-emulator' },
    name,
  );
  clients.push(app);
  const auth = getAuth(app);
  connectAuthEmulator(auth, `http://127.0.0.1:${authPort}`, {
    disableWarnings: true,
  });
  const db = getFirestore(app);
  connectFirestoreEmulator(db, '127.0.0.1', firestorePort);
  if (!role) return { db };
  const { user } = await createUserWithEmailAndPassword(
    auth,
    `${name}-${suffix}@example.test`,
    secret,
  );
  const r = await fetch(`${root}/members/${user.uid}`, {
    method: 'PATCH',
    headers: {
      Authorization: 'Bearer owner',
      'Content-Type': 'application/json',
    },
    body: JSON.stringify({ fields: { role: { stringValue: role } } }),
  });
  assert.equal(r.ok, true, `Could not seed role: ${await r.text()}`);
  return { db, uid: user.uid, email: user.email };
}

function start({ db, uid }, shift, marker, fields = {}) {
  const b = writeBatch(db);
  b.set(shift, {
    driverId: uid,
    plate: '1234567',
    startKm: 50,
    startNote: 'Started',
    status: 'open',
    openedAt: serverTimestamp(),
    ...fields,
  });
  b.set(marker, { shiftId: shift.id });
  return b.commit();
}

function finish({ db }, shift, marker, fields = {}) {
  const b = writeBatch(db);
  b.update(shift, {
    status: 'closed',
    closedAt: serverTimestamp(),
    endKm: 75,
    endNote: 'Done',
    ...fields,
  });
  b.delete(marker);
  return b.commit();
}
const denied = (p) => assert.rejects(p, { code: 'permission-denied' });
let browser;

try {
  const driver = await client('driver', 'driver');
  const other = await client('other', 'driver');
  const admin = await client('admin', 'admin');
  const anon = await client('anonymous');
  const profile = doc(admin.db, 'driverProfiles', driver.uid);
  const ownProfile = doc(driver.db, 'driverProfiles', driver.uid);
  assert.equal((await getDocFromServer(ownProfile)).exists(), false);
  assert.equal((await getDocFromServer(profile)).exists(), false);
  await denied(getDocFromServer(doc(other.db, 'driverProfiles', driver.uid)));
  await denied(getDocFromServer(doc(anon.db, 'driverProfiles', driver.uid)));
  await denied(getDocsFromServer(collection(admin.db, 'driverProfiles')));
  await denied(getDocsFromServer(collection(driver.db, 'driverProfiles')));
  await denied(
    setDoc(doc(other.db, 'driverProfiles', driver.uid), {
      displayName: 'Wrong account',
    }),
  );
  await denied(setDoc(profile, { displayName: 'Admin cannot create' }));
  for (const displayName of [
    '',
    '   ',
    ' Leading',
    'Trailing ',
    'One\nTwo',
    'a'.repeat(101),
    42,
  ]) {
    await denied(setDoc(ownProfile, { displayName }));
  }
  await denied(
    setDoc(ownProfile, { displayName: 'Valid', email: driver.email }),
  );
  const marker = doc(driver.db, 'activeShifts', driver.uid);
  const shift = doc(collection(driver.db, 'shifts'));
  await denied(
    setDoc(doc(driver.db, 'members', driver.uid), { role: 'admin' }),
  );
  await denied(start(driver, shift, marker, { plate: 'bad' }));
  await denied(start(driver, shift, marker, { driverId: other.uid }));
  await denied(
    setDoc(shift, {
      driverId: driver.uid,
      plate: '1234567',
      startKm: 50,
      startNote: '',
      status: 'open',
      openedAt: serverTimestamp(),
    }),
  );
  await start(driver, shift, marker);
  assert.equal((await getDocFromServer(marker)).data().shiftId, shift.id);
  await denied(start(driver, doc(collection(driver.db, 'shifts')), marker));
  await denied(getDocFromServer(doc(other.db, 'shifts', shift.id)));
  await denied(getDocFromServer(doc(anon.db, 'shifts', shift.id)));
  await denied(getDocsFromServer(collection(other.db, 'shifts')));
  await denied(deleteDoc(doc(admin.db, 'shifts', shift.id)));
  const adminList = query(
    collection(admin.db, 'shifts'),
    orderBy('openedAt', 'desc'),
    limit(100),
  );
  assert.equal(
    (await getDocsFromServer(adminList)).docs
      .find((s) => s.id === shift.id)
      .data().status,
    'open',
  );
  assert.equal(
    (
      await getDocsFromServer(
        query(collection(admin.db, 'shifts'), where('status', '==', 'open')),
      )
    ).docs.some((d) => d.id === shift.id),
    true,
  );
  await denied(finish(driver, shift, marker, { endKm: 49 }));
  await denied(finish(driver, shift, marker, { startKm: 0 }));
  await denied(deleteDoc(marker));
  let page;
  const adminUrl = process.env.VEHICLE_TEST_ADMIN_URL;
  if (adminUrl) {
    assert.equal(new URL(adminUrl).origin, 'http://127.0.0.1:3927');
    const { chromium } = await import('@playwright/test');
    const chromePath = process.env.VEHICLE_TEST_CHROME;
    browser = await chromium.launch(
      chromePath ? { executablePath: chromePath } : {},
    );
    page = await browser.newPage();
    await page.goto(adminUrl);
    await page.getByLabel('כתובת אימייל').fill(admin.email);
    await page.getByLabel('סיסמה').fill(secret);
    await page.getByRole('button', { name: 'כניסה למנהל' }).click();
    await page
      .getByRole('list', { name: 'רכבים במשמרות פתוחות' })
      .getByText(`נהג · ${driver.uid.slice(-6)}`, { exact: true })
      .waitFor();
  }
  await setDoc(ownProfile, { displayName: 'נהג הדגמה' });
  assert.equal(
    (await getDocFromServer(ownProfile)).data().displayName,
    'נהג הדגמה',
  );
  assert.equal(
    (await getDocFromServer(profile)).data().displayName,
    'נהג הדגמה',
  );
  await denied(setDoc(ownProfile, { displayName: 'Cannot edit' }));
  await denied(deleteDoc(ownProfile));
  if (page) {
    await page
      .getByRole('list', { name: 'רכבים במשמרות פתוחות' })
      .getByText('נהג הדגמה')
      .waitFor();
  }
  await finish(driver, shift, marker);
  if (page) {
    await page
      .getByRole('list', { name: 'היסטוריית משמרות סגורות' })
      .getByText('נהג הדגמה')
      .waitFor();
    await page
      .getByRole('list', { name: 'היסטוריית משמרות סגורות' })
      .getByText('מרחק במשמרת')
      .waitFor();
    const total = await page.getByText(/סך מרחק במשמרות המוצגות/).textContent();
    assert.match(total, /25 ק״מ/);
    await page.getByRole('button', { name: 'התנתקות' }).click();
    await page.getByRole('button', { name: 'כניסה למנהל' }).waitFor();
    console.log(
      'Admin browser: Auth emulator sign-in and live shift update passed.',
    );
  }
  const closed = (
    await getDocsFromServer(
      query(
        collection(admin.db, 'shifts'),
        orderBy('closedAt', 'desc'),
        limit(100),
      ),
    )
  ).docs
    .find((s) => s.id === shift.id)
    .data();
  assert.equal(closed.status, 'closed');
  assert.equal(closed.startKm, 50);
  assert.equal(closed.endKm, 75);
  assert.equal(closed.closedAt.toMillis() >= closed.openedAt.toMillis(), true);
  assert.equal((await getDocFromServer(marker)).exists(), false);
  await denied(deleteDoc(shift));
  await start(driver, doc(collection(driver.db, 'shifts')), marker);
  console.log(
    'Firebase emulator: driver profile ownership, atomic shift lifecycle, role isolation and admin query passed.',
  );
} finally {
  await browser?.close();
  await Promise.all(clients.map(deleteApp));
}
