import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { fileURLToPath } from 'node:url';
import { after, before, beforeEach, test } from 'node:test';
import {
  assertFails,
  assertSucceeds,
  initializeTestEnvironment,
} from '@firebase/rules-unit-testing';
import {
  collection,
  disableNetwork,
  getDocsFromServer,
  deleteDoc,
  doc,
  getDoc,
  getDocs,
  query,
  setDoc,
  serverTimestamp,
  updateDoc,
  where,
} from 'firebase/firestore';

const projectId = 'demo-tune-world-rules';
const rules = readFileSync(fileURLToPath(new URL('../rules.json', import.meta.url)), 'utf8');
let env;

before(async () => {
  env = await initializeTestEnvironment({
    projectId,
    firestore: { rules, host: '127.0.0.1', port: 8081 },
  });
});

beforeEach(async () => {
  await env.clearFirestore();
  await env.withSecurityRulesDisabled(async (context) => {
    const db = context.firestore();
    await setDoc(doc(db, 'users/alice'), { name: 'Alice', email: 'alice@example.com' });
    await setDoc(doc(db, 'users/bob'), { name: 'Bob', email: 'bob@example.com' });
    await setDoc(doc(db, 'audios/public-track'), {
      name: 'Public track', nameLowercase: 'public track', userId: 'alice',
      userName: 'Alice', audioUrl: 'https://media.example/track.mp3',
      thumbnailImageUrl: '', visibility: 'public',
    });
    await setDoc(doc(db, 'audios/private-track'), {
      name: 'Private track', nameLowercase: 'private track', userId: 'bob',
      userName: 'Bob', audioUrl: 'https://media.example/private.mp3',
      thumbnailImageUrl: '', visibility: 'private',
    });
    await setDoc(doc(db, 'playlists/alice-list'), {
      name: 'Alice list', nameLowercase: 'alice list', userId: 'alice',
      visibility: 'public', imageUrl: '',
    });
    await setDoc(doc(db, 'playlists/bob-private-list'), {
      name: 'Bob private list', nameLowercase: 'bob private list', userId: 'bob',
      visibility: 'private', imageUrl: '',
    });
    await setDoc(doc(db, 'audioPlaylists/alice-list__public-track'), {
      playlistId: 'alice-list', audioId: 'public-track',
    });
    await setDoc(doc(db, 'audioPlaylists/bob-private-list__private-track'), {
      playlistId: 'bob-private-list', audioId: 'private-track',
    });
    await setDoc(doc(db, 'legacyAccountMappings/legacy-alice'), {
      legacyId: 'legacy-alice', firebaseUid: 'alice',
    });
  });
});

after(async () => env?.cleanup());

test('public audio can be read without sign-in', async () => {
  const db = env.unauthenticatedContext().firestore();
  await assertSucceeds(getDoc(doc(db, 'audios/public-track')));
  await assertFails(getDoc(doc(db, 'audios/private-track')));
});

test('anyone can list tracks in a public playlist but not a private playlist', async () => {
  const db = env.unauthenticatedContext().firestore();
  const publicLinks = query(
    collection(db, 'audioPlaylists'), where('playlistId', '==', 'alice-list'),
  );
  const privateLinks = query(
    collection(db, 'audioPlaylists'), where('playlistId', '==', 'bob-private-list'),
  );
  const links = await assertSucceeds(getDocs(publicLinks));
  assert.equal(links.size, 1);
  await assertFails(getDocs(privateLinks));
});

test('audio owner can list and remove their track from any playlist', async () => {
  const db = env.authenticatedContext('bob').firestore();
  const links = query(
    collection(db, 'audioPlaylists'), where('audioId', '==', 'private-track'),
  );
  const snapshot = await assertSucceeds(getDocs(links));
  assert.equal(snapshot.size, 1);
  await assertSucceeds(deleteDoc(doc(db, 'audioPlaylists/bob-private-list__private-track')));
  await assertSucceeds(deleteDoc(doc(db, 'audios/private-track')));
});

test('owner can edit own audio but cannot transfer ownership', async () => {
  const db = env.authenticatedContext('alice', { email: 'alice@example.com' }).firestore();
  await assertSucceeds(updateDoc(doc(db, 'audios/public-track'), { name: 'Updated title', nameLowercase: 'updated title' }));
  await assertFails(updateDoc(doc(db, 'audios/public-track'), { userId: 'bob' }));
});

test('another user cannot create content in someone else’s name', async () => {
  const db = env.authenticatedContext('bob', { email: 'bob@example.com' }).firestore();
  await assertFails(setDoc(doc(db, 'audios/forged'), {
    name: 'Forged', nameLowercase: 'forged', userId: 'alice', userName: 'Alice',
    audioUrl: 'https://media.example/forged.mp3', thumbnailImageUrl: '', visibility: 'public',
  }));
});

test('audio creation validates optional application media metadata', async () => {
  const db = env.authenticatedContext('alice', { email: 'alice@example.com' }).firestore();
  await assertSucceeds(setDoc(doc(db, 'audios/valid-metadata'), {
    name: 'Valid metadata', nameLowercase: 'valid metadata', userId: 'alice',
    userName: 'Alice', audioUrl: 'https://media.example/valid.m4a',
    thumbnailImageUrl: '', visibility: 'public', mediaType: 'audio',
    mimeType: 'audio/mp4', cloudinaryResourceType: 'video', bytes: 1024,
    duration: 3.25,
  }));
  await assertSucceeds(setDoc(doc(db, 'audios/legacy-client'), {
    name: 'Older client', nameLowercase: 'older client', userId: 'alice',
    userName: 'Alice', audioUrl: 'https://media.example/older.mp3',
    thumbnailImageUrl: '', visibility: 'public',
  }));
  await assertFails(setDoc(doc(db, 'audios/wrong-media-type'), {
    name: 'Wrong media', nameLowercase: 'wrong media', userId: 'alice',
    userName: 'Alice', audioUrl: 'https://media.example/wrong.m4a',
    thumbnailImageUrl: '', visibility: 'public', mediaType: 'video',
  }));
  await assertFails(setDoc(doc(db, 'audios/wrong-mime'), {
    name: 'Wrong MIME', nameLowercase: 'wrong mime', userId: 'alice',
    userName: 'Alice', audioUrl: 'https://media.example/wrong.mp3',
    thumbnailImageUrl: '', visibility: 'public', mediaType: 'audio',
    mimeType: 'application/octet-stream',
  }));
  await assertFails(setDoc(doc(db, 'audios/wrong-resource-type'), {
    name: 'Wrong resource', nameLowercase: 'wrong resource', userId: 'alice',
    userName: 'Alice', audioUrl: 'https://media.example/wrong.mp3',
    thumbnailImageUrl: '', visibility: 'public', mediaType: 'audio',
    cloudinaryResourceType: 'audio',
  }));
});

test('legacy audio without mediaType remains editable until metadata migration', async () => {
  const db = env.authenticatedContext('alice', { email: 'alice@example.com' }).firestore();
  await assertSucceeds(updateDoc(doc(db, 'audios/public-track'), {
    name: 'Edited legacy track', nameLowercase: 'edited legacy track',
  }));
  await assertFails(updateDoc(doc(db, 'audios/public-track'), { mediaType: 'video' }));
});

test('playlist owner can add a deterministic relation; other users cannot', async () => {
  const ownerDb = env.authenticatedContext('alice').firestore();
  const otherDb = env.authenticatedContext('bob').firestore();
  const relation = doc(ownerDb, 'audioPlaylists/alice-list__public-track');
  await assertSucceeds(deleteDoc(relation));
  await assertSucceeds(setDoc(relation, {
    playlistId: 'alice-list', audioId: 'public-track', createdAt: serverTimestamp(),
  }));
  await assertSucceeds(deleteDoc(relation));
  await assertFails(setDoc(relation, {
    playlistId: 'alice-list', audioId: 'public-track', createdAt: serverTimestamp(),
    position: 0,
  }));
  await assertSucceeds(setDoc(relation, {
    playlistId: 'alice-list', audioId: 'public-track', createdAt: serverTimestamp(),
    position: 1,
  }));
  await assertFails(setDoc(doc(ownerDb, 'audioPlaylists/alice-list__private-track'), {
    playlistId: 'alice-list', audioId: 'private-track', createdAt: serverTimestamp(),
    position: 1,
  }));
  await assertFails(setDoc(doc(otherDb, 'audioPlaylists/alice-list__private-track'), {
    playlistId: 'alice-list', audioId: 'private-track', createdAt: serverTimestamp(),
    position: 1,
  }));
});

test('playlist owner can reorder a relation without changing its references', async () => {
  const ownerDb = env.authenticatedContext('alice').firestore();
  const otherDb = env.authenticatedContext('bob').firestore();
  const relation = doc(ownerDb, 'audioPlaylists/alice-list__public-track');
  await assertSucceeds(updateDoc(relation, { position: 2 }));
  await assertFails(updateDoc(relation, { audioId: 'private-track' }));
  await assertFails(updateDoc(
    doc(otherDb, 'audioPlaylists/alice-list__public-track'),
    { position: 3 },
  ));
});

test('playlist owner can edit and delete their playlist only', async () => {
  const ownerDb = env.authenticatedContext('alice').firestore();
  const otherDb = env.authenticatedContext('bob').firestore();
  await assertSucceeds(updateDoc(doc(ownerDb, 'playlists/alice-list'), {
    name: 'Renamed list', nameLowercase: 'renamed list', updatedAt: serverTimestamp(),
  }));
  await assertFails(updateDoc(doc(otherDb, 'playlists/alice-list'), {
    name: 'Hijacked list', nameLowercase: 'hijacked list',
  }));
  await assertSucceeds(deleteDoc(doc(ownerDb, 'playlists/alice-list')));
  await assertFails(deleteDoc(doc(ownerDb, 'playlists/bob-private-list')));
});

test('legacy account mappings are inaccessible to clients', async () => {
  const db = env.authenticatedContext('alice').firestore();
  await assertFails(getDoc(doc(db, 'legacyAccountMappings/legacy-alice')));
  await assertFails(getDocs(query(collection(db, 'legacyAccountMappings'), where('firebaseUid', '==', 'alice'))));
});

test('membership lookup works before creation and persists across clients', async () => {
  const db = env.authenticatedContext('bob').firestore();
  const links = collection(db, 'audioPlaylists');
  const lookup = query(links, where('playlistId', '==', 'bob-private-list'), where('audioId', '==', 'public-track'));
  const ref = doc(links, 'bob-private-list__public-track');
  await assertFails(getDoc(ref)); // Prior client attempted this missing-document read.
  assert.equal((await assertSucceeds(getDocs(lookup))).size, 0);
  const payload = { playlistId: 'bob-private-list', audioId: 'public-track', createdAt: serverTimestamp(), position: 2 };
  await assertSucceeds(setDoc(ref, payload));
  await assertFails(setDoc(ref, payload));
  assert.equal((await getDocs(lookup)).size, 1);
  const fresh = env.authenticatedContext('bob').firestore();
  assert.equal((await getDoc(doc(fresh, ref.path))).exists(), true);
  await assertSucceeds(deleteDoc(ref));
  assert.equal((await getDoc(doc(db, 'audios/public-track'))).exists(), true);
  assert.equal((await getDoc(doc(db, 'audioPlaylists/alice-list__public-track'))).exists(), true);
  await assertFails(setDoc(ref, {...payload, audioId: 'missing'}));
  await assertFails(setDoc(doc(env.unauthenticatedContext().firestore(), ref.path), payload));
});

test('empty playlist, offline lookup, and concurrent insert', async () => {
  const db = env.authenticatedContext('alice').firestore();
  await setDoc(doc(db, 'playlists/empty'), {userId:'alice', name:'Empty', visibility:'private'});
  const ref = doc(db, 'audioPlaylists/empty__public-track');
  const payload = {playlistId:'empty', audioId:'public-track', createdAt:serverTimestamp(), position:1};
  const results = await Promise.allSettled([setDoc(ref,payload), setDoc(ref,payload)]);
  assert.ok(results.some(r => r.status === 'fulfilled'));
  const lookup = query(collection(db,'audioPlaylists'),where('playlistId','==','empty'));
  assert.equal((await getDocs(lookup)).size,1);
  await disableNetwork(db);
  await assert.rejects(getDocsFromServer(lookup));
});

test('likes are canonical, private, immutable references to readable tracks', async () => {
  const alice = env.authenticatedContext('alice').firestore();
  const bob = env.authenticatedContext('bob').firestore();
  const data = {userId: 'alice', audioId: 'public-track', createdAt: serverTimestamp()};
  const path = 'likedSongs/alice__public-track';
  await assertFails(setDoc(doc(bob, path), data));
  await assertFails(setDoc(doc(alice, 'likedSongs/duplicate'), data));
  await assertFails(setDoc(doc(alice, 'likedSongs/alice__private-track'), {...data, audioId: 'private-track'}));
  await assertSucceeds(setDoc(doc(alice, path), data));
  await assertSucceeds(getDocs(query(collection(alice, 'likedSongs'), where('userId', '==', 'alice'))));
  await assertFails(getDocs(collection(alice, 'likedSongs')));
  await assertFails(getDoc(doc(bob, path)));
  await assertFails(updateDoc(doc(alice, path), {audioId: 'another-track'}));
  await assertFails(deleteDoc(doc(bob, path)));
  await assertSucceeds(deleteDoc(doc(alice, path)));
});
