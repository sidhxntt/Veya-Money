import { CopyObjectCommand, DeleteObjectsCommand, GetObjectCommand, ListObjectsV2Command, PutObjectCommand, S3Client } from '@aws-sdk/client-s3';
import { getSignedUrl } from '@aws-sdk/s3-request-presigner';
import { config } from '../config.js';
import { unavailable } from './errors.js';

const keys = config.S3_ACCESS_KEY && config.S3_SECRET_KEY
  ? { accessKeyId: config.S3_ACCESS_KEY, secretAccessKey: config.S3_SECRET_KEY }
  : null;
const makeClient = (endpoint: string | undefined) => keys
  ? new S3Client({ region: config.S3_REGION, endpoint, forcePathStyle: Boolean(config.S3_ENDPOINT), credentials: keys })
  : null;

/** Presigned URLs are made against the endpoint the phone can reach. */
const publicClient = makeClient(config.S3_PUBLIC_ENDPOINT ?? config.S3_ENDPOINT);
/** Calls the server makes itself go to the endpoint it can reach (inside Docker that's `storage`, not localhost). */
const serverClient = makeClient(config.S3_ENDPOINT);

function need(client: S3Client | null): S3Client {
  if (!client) throw unavailable('File uploads are not set up');
  return client;
}

/** The size is signed into the URL, so storage refuses a file of any other size. */
export const uploadUrl = (key: string, contentType: string, size: number) =>
  getSignedUrl(need(publicClient), new PutObjectCommand({ Bucket: config.S3_BUCKET, Key: key, ContentType: contentType, ContentLength: size }), {
    expiresIn: 300,
    signableHeaders: new Set(['content-length']),
  });

export const downloadUrl = (key: string) =>
  getSignedUrl(need(publicClient), new GetObjectCommand({ Bucket: config.S3_BUCKET, Key: key }), { expiresIn: 3600 });

/** Copies every file under one folder to another, keeping the rest of each key (merging two accounts). */
export async function copyPrefix(from: string, to: string): Promise<number> {
  if (!serverClient) return 0;
  let copied = 0;
  let token: string | undefined;
  do {
    const page = await serverClient.send(new ListObjectsV2Command({ Bucket: config.S3_BUCKET, Prefix: from, ContinuationToken: token }));
    for (const object of page.Contents ?? []) {
      if (!object.Key) continue;
      await serverClient.send(new CopyObjectCommand({
        Bucket: config.S3_BUCKET, Key: to + object.Key.slice(from.length), CopySource: `${config.S3_BUCKET}/${object.Key}`,
      }));
      copied += 1;
    }
    token = page.IsTruncated ? page.NextContinuationToken : undefined;
  } while (token);
  return copied;
}

/** Deletes these files (receipts of groups deleted for good). Returns how many it asked storage to remove. */
export async function deleteKeys(keys: string[]): Promise<number> {
  if (!serverClient || keys.length === 0) return 0;
  for (let i = 0; i < keys.length; i += 1000) {
    await serverClient.send(new DeleteObjectsCommand({
      Bucket: config.S3_BUCKET, Delete: { Objects: keys.slice(i, i + 1000).map((Key) => ({ Key })), Quiet: true },
    }));
  }
  return keys.length;
}

/** Deletes every file under a folder, e.g. `receipts/<userId>/` when an account is deleted. Returns how many. */
export async function deletePrefix(prefix: string): Promise<number> {
  if (!serverClient) return 0;
  let removed = 0;
  let token: string | undefined;
  do {
    const page = await serverClient.send(new ListObjectsV2Command({ Bucket: config.S3_BUCKET, Prefix: prefix, ContinuationToken: token }));
    const objects = (page.Contents ?? []).flatMap((o) => (o.Key ? [{ Key: o.Key }] : []));
    if (objects.length) {
      await serverClient.send(new DeleteObjectsCommand({ Bucket: config.S3_BUCKET, Delete: { Objects: objects, Quiet: true } }));
      removed += objects.length;
    }
    token = page.IsTruncated ? page.NextContinuationToken : undefined;
  } while (token);
  return removed;
}

/** Every file under a folder with when it was written, a page at a time (the weekly sweep of unused photos). */
export async function* listFiles(prefix: string): AsyncGenerator<{ key: string; modified: Date }> {
  if (!serverClient) return;
  let token: string | undefined;
  do {
    const page = await serverClient.send(new ListObjectsV2Command({ Bucket: config.S3_BUCKET, Prefix: prefix, ContinuationToken: token }));
    for (const o of page.Contents ?? []) if (o.Key) yield { key: o.Key, modified: o.LastModified ?? new Date(0) };
    token = page.IsTruncated ? page.NextContinuationToken : undefined;
  } while (token);
}
