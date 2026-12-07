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
  deleteField,
  doc,
  getDocFromServer,
  getFirestore,
  onSnapshot,
  serverTimestamp,
  setDoc,
  updateDoc,
} from 'firebase/firestore';

const projectId = process.env.VEHICLE_SERVICE_TEST_PROJECT;
const authHost = process.env.FIREBASE_AUTH_EMULATOR_HOST;
const firestoreHost = process.env.FIRESTORE_EMULATOR_HOST;
assert.equal(projectId, 'demo-vehiclelogbook-service-ci');
assert.equal(authHost, '127.0.0.1:19099');
assert.equal(firestoreHost, '127.0.0.1:18080');
const root = `http://${firestoreHost}/v1/projects/${projectId}/databases/(default)/documents`;
const apps = [];
const denial = (result) =>
  assert.rejects(result, { code: 'permission-denied' });

async function client(name, role) {
  const app = initializeApp(
    { projectId, apiKey: 'service-test-emulator' },
    name,
  );
  apps.push(app);
  const auth = getAuth(app);
  connectAuthEmulator(auth, `http://${authHost}`, { disableWarnings: true });
  const db = getFirestore(app);
  connectFirestoreEmulator(db, '127.0.0.1', 18080);
  if (!role) return { db };
  const { user } = await createUserWithEmailAndPassword(
    auth,
    `${name}-${Date.now()}@example.test`,
    'Local-only-vehicle-service-test',
  );
  const response = await fetch(`${root}/members/${user.uid}`, {
    method: 'PATCH',
    headers: {
      Authorization: 'Bearer owner',
      'Content-Type': 'application/json',
    },
    body: JSON.stringify({ fields: { role: { stringValue: role } } }),
  });
  assert.equal(response.ok, true, 'Test role provisioning failed');
  return { db, uid: user.uid };
}

function waitForStage(ref, stage) {
  return new Promise((resolve, reject) => {
    function finish(error) {
      clearTimeout(timer);
      unsubscribe();
      if (error) reject(error);
      else resolve();
    }
    const timer = setTimeout(
      () => finish(new Error(`No live ${stage} update`)),
      10000,
    );
    const unsubscribe = onSnapshot(
      ref,
      (snap) => {
        if (snap.data()?.stage === stage) finish();
      },
      finish,
    );
  });
}

async function transition(driverRef, adminRef, stage, field) {
  await Promise.all([
    waitForStage(adminRef, stage),
    updateDoc(driverRef, { stage, [field]: serverTimestamp() }),
  ]);
}

try {
  const driver = await client('driver', 'driver');
  const other = await client('other', 'driver');
  const admin = await client('admin', 'admin');
  const anonymous = await client('anonymous');
  const record = doc(collection(driver.db, 'serviceEvents'));
  const adminRef = doc(admin.db, 'serviceEvents', record.id);
  const initial = {
    driverId: driver.uid,
    plate: '1234567',
    kind: 'garage',
    place: 'Demo garage',
    note: '',
    stage: 'arrived',
    arrivedAt: serverTimestamp(),
  };
  assert.equal(
    (
      await getDocFromServer(doc(driver.db, 'activeShifts', driver.uid))
    ).exists(),
    false,
  );
  await denial(setDoc(record, { ...initial, kind: 'unknown' }));
  await denial(setDoc(record, { ...initial, driverId: other.uid }));
  await denial(setDoc(record, { ...initial, stage: 'departed' }));
  await Promise.all([
    waitForStage(adminRef, 'arrived'),
    setDoc(record, initial),
  ]);
  await denial(getDocFromServer(doc(other.db, 'serviceEvents', record.id)));
  await denial(getDocFromServer(doc(anonymous.db, 'serviceEvents', record.id)));
  await denial(
    updateDoc(adminRef, { stage: 'departed', departedAt: serverTimestamp() }),
  );
  await denial(
    updateDoc(record, { stage: 'pickedUp', pickedUpAt: serverTimestamp() }),
  );
  await denial(
    updateDoc(record, {
      stage: 'handedOver',
      handedOverAt: serverTimestamp(),
      plate: '7654321',
    }),
  );
  await transition(record, adminRef, 'handedOver', 'handedOverAt');
  await denial(
    updateDoc(record, { stage: 'departed', departedAt: serverTimestamp() }),
  );
  await transition(record, adminRef, 'pickedUp', 'pickedUpAt');
  await transition(record, adminRef, 'departed', 'departedAt');
  const actual = (await getDocFromServer(adminRef)).data();
  assert.ok(actual.arrivedAt.toMillis() <= actual.handedOverAt.toMillis());
  assert.ok(actual.handedOverAt.toMillis() <= actual.pickedUpAt.toMillis());
  assert.ok(actual.pickedUpAt.toMillis() <= actual.departedAt.toMillis());
  await denial(updateDoc(record, { stage: 'arrived' }));
  await denial(deleteDoc(record));

  const quick = doc(collection(driver.db, 'serviceEvents'));
  await denial(setDoc(quick, { ...initial, arrivalKm: -1 }));
  await denial(setDoc(quick, { ...initial, arrivalKm: 10.5 }));
  await denial(setDoc(quick, { ...initial, departureKm: 72000 }));
  await setDoc(quick, { ...initial, kind: 'wash', arrivalKm: 72000 });
  const quickAdmin = doc(admin.db, 'serviceEvents', quick.id);
  await denial(updateDoc(quick, { departureKm: 72000 }));
  await denial(
    updateDoc(quick, {
      stage: 'departed',
      departedAt: serverTimestamp(),
      departureKm: 71999,
    }),
  );
  await denial(updateDoc(quick, { place: '  ' }));
  await denial(updateDoc(quickAdmin, { note: 'Admin cannot edit.' }));
  await denial(
    updateDoc(doc(other.db, 'serviceEvents', quick.id), {
      note: 'Other cannot edit.',
    }),
  );
  await denial(
    updateDoc(quick, {
      note: 'No new timestamp.',
      arrivedAt: serverTimestamp(),
    }),
  );
  await updateDoc(quick, {
    place: 'Updated service location',
    note: 'Notes corrected',
    arrivalKm: 72001,
  });
  await updateDoc(quick, {
    stage: 'departed',
    departedAt: serverTimestamp(),
    departureKm: 72001,
  });
  const equal = (await getDocFromServer(quickAdmin)).data();
  assert.equal(equal.departureKm, equal.arrivalKm);
  await denial(updateDoc(quick, { arrivalKm: 72002 }));
  await updateDoc(quick, { kind: 'tires', departureKm: 72006 });
  const changed = (await getDocFromServer(quickAdmin)).data();
  assert.equal(changed.kind, 'tires');
  assert.equal(changed.departureKm, 72006);
  assert.equal(changed.arrivedAt.toMillis(), equal.arrivedAt.toMillis());
  assert.equal(changed.departedAt.toMillis(), equal.departedAt.toMillis());
  await updateDoc(quick, { departureKm: deleteField() });
  assert.equal(
    (await getDocFromServer(quickAdmin)).data().departureKm,
    undefined,
  );
  const withoutMileage = doc(collection(driver.db, 'serviceEvents'));
  await setDoc(withoutMileage, { ...initial, kind: 'wash' });
  await transition(
    withoutMileage,
    doc(admin.db, 'serviceEvents', withoutMileage.id),
    'departed',
    'departedAt',
  );
  console.log(
    'Service events verified: independent arrival, four separate timestamps, live admin, optional handover, and restricted writes.',
  );
} finally {
  await Promise.all(apps.map((app) => deleteApp(app)));
}
