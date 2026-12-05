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
  doc,
  getDocsFromServer,
  getFirestore,
  query,
  serverTimestamp,
  setDoc,
  where,
} from 'firebase/firestore';
import {
  connectStorageEmulator,
  deleteObject,
  getBytes,
  getMetadata,
  getStorage,
  listAll,
  ref,
  uploadBytes,
} from 'firebase/storage';

const projectId = 'demo-vehiclelogbook-photos-ci';
const apps = [];
async function client(name, role) {
  const app = initializeApp(
    {
      projectId,
      apiKey: 'vehicle-storage-test-emulator',
      storageBucket: `${projectId}.appspot.com`,
    },
    name,
  );
  apps.push(app);
  const auth = getAuth(app);
  connectAuthEmulator(auth, 'http://127.0.0.1:29099', {
    disableWarnings: true,
  });
  const db = getFirestore(app);
  connectFirestoreEmulator(db, '127.0.0.1', 28080);
  const storage = getStorage(app);
  connectStorageEmulator(storage, '127.0.0.1', 29199);
  if (!role) return { db, storage };
  const { user } = await createUserWithEmailAndPassword(
    auth,
    `${name}@example.test`,
    'Emulator-only-vehicle-photos',
  );
  const r = await fetch(
    `http://127.0.0.1:28080/v1/projects/${projectId}/databases/(default)/documents/members/${user.uid}`,
    {
      method: 'PATCH',
      headers: {
        Authorization: 'Bearer owner',
        'Content-Type': 'application/json',
      },
      body: JSON.stringify({ fields: { role: { stringValue: role } } }),
    },
  );
  assert.equal(r.ok, true, `Could not seed role: ${await r.text()}`);
  return { db, storage, uid: user.uid };
}

const sample = new Uint8Array([0xff, 0xd8, 0xff, 0xd9]);
const metadata = {
  contentType: 'image/jpeg',
  cacheControl: 'private, no-store',
};
const denied = (promise) =>
  assert.rejects(promise, { code: 'storage/unauthorized' });
const path = (uid, id, name = 'front.jpg') =>
  `serviceEventPhotos/${uid}/${id}/${name}`;

try {
  const owner = await client('owner', 'driver');
  const other = await client('other', 'driver');
  const admin = await client('admin', 'admin');
  const anon = await client('anonymous');
  const events = collection(owner.db, 'serviceEvents');
  const event = doc(events);
  await denied(
    uploadBytes(
      ref(owner.storage, path(owner.uid, event.id)),
      sample,
      metadata,
    ),
  );
  await setDoc(event, {
    driverId: owner.uid,
    plate: '1234567',
    kind: 'wash',
    place: 'Synthetic location',
    stage: 'arrived',
    note: '',
    arrivedAt: serverTimestamp(),
  });

  for (const side of ['front', 'right', 'rear', 'left']) {
    const pointer = ref(
      owner.storage,
      path(owner.uid, event.id, `${side}.jpg`),
    );
    const first = await uploadBytes(pointer, sample, metadata);
    assert.equal(first.ref.fullPath, pointer.fullPath);
    assert.equal((await getMetadata(pointer)).contentType, 'image/jpeg');
  }

  const key = path(owner.uid, event.id);
  const front = ref(owner.storage, key);
  const retry = await uploadBytes(
    front,
    new Uint8Array([0xff, 0xd8, 0xff, 0xaa, 0xff, 0xd9]),
    metadata,
  );
  assert.equal(retry.ref.fullPath, key);
  assert.equal((await getMetadata(front)).size, 6);
  const saved = await getDocsFromServer(
    query(events, where('driverId', '==', owner.uid)),
  );
  assert.deepEqual(
    saved.docs.map(({ id }) => id),
    [event.id],
  );

  await denied(getMetadata(ref(other.storage, key)));
  assert.equal((await getMetadata(ref(admin.storage, key))).size, 6);
  assert.deepEqual(
    [
      ...new Uint8Array(
        await getBytes(ref(admin.storage, key), 8 * 1024 * 1024),
      ),
    ],
    [0xff, 0xd8, 0xff, 0xaa, 0xff, 0xd9],
  );
  await denied(uploadBytes(ref(admin.storage, key), sample, metadata));
  await denied(
    uploadBytes(
      ref(admin.storage, path(admin.uid, event.id)),
      sample,
      metadata,
    ),
  );
  await denied(deleteObject(ref(admin.storage, key)));
  await denied(
    listAll(ref(admin.storage, `serviceEventPhotos/${owner.uid}/${event.id}`)),
  );
  await denied(getMetadata(ref(admin.storage, path(admin.uid, event.id))));
  await denied(getMetadata(ref(anon.storage, key)));
  await denied(uploadBytes(ref(other.storage, key), sample, metadata));
  await denied(
    uploadBytes(
      ref(other.storage, path(other.uid, event.id)),
      sample,
      metadata,
    ),
  );
  await denied(
    uploadBytes(
      ref(owner.storage, path(owner.uid, event.id, 'roof.jpg')),
      sample,
      metadata,
    ),
  );
  await denied(uploadBytes(front, sample, { contentType: 'image/png' }));
  await denied(uploadBytes(front, new Uint8Array(3), metadata));
  await denied(
    uploadBytes(front, new Uint8Array(8 * 1024 * 1024 + 1), metadata),
  );
  await denied(deleteObject(front));
  await denied(
    listAll(ref(owner.storage, `serviceEventPhotos/${owner.uid}/${event.id}`)),
  );
  console.log(
    'Storage photo rules: existing event ownership, admin read-only, four slots, retry, MIME/size and private access passed.',
  );
} finally {
  await Promise.all(apps.map(deleteApp));
}
