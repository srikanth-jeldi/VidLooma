import { S3Client, ListObjectsV2Command, HeadObjectCommand, PutObjectCommand, GetObjectCommand, DeleteObjectCommand } from '@aws-sdk/client-s3';
import { createReadStream } from 'node:fs';

export async function connectStorage(env) {
  const { R2_ACCOUNT_ID, R2_BUCKET, R2_ACCESS_KEY_ID, R2_SECRET_ACCESS_KEY } = env;
  if (!/^[a-f0-9]{32}$/i.test(R2_ACCOUNT_ID || '') || !R2_BUCKET || !R2_ACCESS_KEY_ID || !R2_SECRET_ACCESS_KEY) {
    throw new Error('Cloud mode requires an R2 account ID, bucket and bucket-scoped credentials.');
  }
  const client = new S3Client({
    endpoint: 'https://' + R2_ACCOUNT_ID + '.r2.cloudflarestorage.com',
    region: 'auto',
    credentials: { accessKeyId: R2_ACCESS_KEY_ID, secretAccessKey: R2_SECRET_ACCESS_KEY },
  });
  const Prefix = 'demo/';
  const target = id => ({ Bucket: R2_BUCKET, Key: Prefix + id + '.mp4' });
  let used = 0;
  let token;
  do {
    const result = await client.send(new ListObjectsV2Command({ Bucket: R2_BUCKET, Prefix, ContinuationToken: token }));
    for (const item of result.Contents || []) used += item.Size;
    token = result.NextContinuationToken;
  } while (token);
  return {
    used,
    async put(id, file, size) {
      await client.send(new PutObjectCommand({
        ...target(id), Body: createReadStream(file), ContentLength: size, ContentType: 'video/mp4',
      }));
    },
    async remove(id) {
      await client.send(new DeleteObjectCommand(target(id)));
    },
    async stat(id) {
      try {
        const result = await client.send(new HeadObjectCommand(target(id)));
        return { size: result.ContentLength };
      } catch (error) {
        if (error.$metadata?.httpStatusCode !== 404) throw error;
      }
    },
    async read(id, start, end) {
      const result = await client.send(new GetObjectCommand({ ...target(id), Range: 'bytes=' + start + '-' + end }));
      return result.Body;
    },
  };
}
