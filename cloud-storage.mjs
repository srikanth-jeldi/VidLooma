import { S3Client, ListObjectsV2Command, HeadObjectCommand, PutObjectCommand, GetObjectCommand, DeleteObjectCommand } from '@aws-sdk/client-s3';
import { getSignedUrl } from '@aws-sdk/s3-request-presigner';
import { createReadStream } from 'node:fs';
import { createHash } from 'node:crypto';

export async function connectStorage(env) {
  const { R2_ACCOUNT_ID, R2_BUCKET, R2_ACCESS_KEY_ID, R2_SECRET_ACCESS_KEY } = env;
  if (!/^[a-f0-9]{32}$/i.test(R2_ACCOUNT_ID || '') || !R2_BUCKET || !R2_ACCESS_KEY_ID || !R2_SECRET_ACCESS_KEY) {
    throw new Error('Cloud mode requires an R2 account ID, bucket and bucket-scoped credentials.');
  }
  const client = new S3Client({
    endpoint: 'https://' + R2_ACCOUNT_ID + '.r2.cloudflarestorage.com',
    region: 'auto',
    // Use R2's fixed-length Content-MD5 transport checksum instead of aws-chunked trailers.
    requestChecksumCalculation: 'WHEN_REQUIRED',
    credentials: { accessKeyId: R2_ACCESS_KEY_ID, secretAccessKey: R2_SECRET_ACCESS_KEY },
  });
  const Prefix = 'demo/';
  const target = id => ({ Bucket: R2_BUCKET, Key: Prefix + id + '.mp4' });
  const viewsTarget = id => ({ Bucket: R2_BUCKET, Key: Prefix + id + '.views' });
  async function readViews(id) {
    try {
      const result = await client.send(new GetObjectCommand(viewsTarget(id)));
      return { views: Number(await result.Body.transformToString()), etag: result.ETag };
    } catch (error) {
      if (error.$metadata?.httpStatusCode !== 404) throw error;
      return { views: 0 };
    }
  }
  async function list() {
    const items = [];
    let token;
    do {
      const result = await client.send(new ListObjectsV2Command({ Bucket: R2_BUCKET, Prefix, ContinuationToken: token }));
      for (const item of result.Contents || []) {
        if (/^demo\/[0-9a-f-]{36}\.mp4$/.test(item.Key)) {
          items.push({ id: item.Key.slice(Prefix.length, -4), size: item.Size, uploadedAt: item.LastModified.getTime() });
        }
      }
      token = result.NextContinuationToken;
    } while (token);
    return items;
  }
  return {
    used: (await list()).reduce((sum, item) => sum + item.size, 0),
    list,
    async views(id) {
      return (await readViews(id)).views;
    },
    async countView(id) {
      for (let attempt = 0; attempt < 6; attempt++) {
        const { views, etag } = await readViews(id);
        try {
          const body = String(views + 1);
          await client.send(new PutObjectCommand({
            ...viewsTarget(id), Body: body, ContentMD5: createHash('md5').update(body).digest('base64'),
            ...(etag ? { IfMatch: etag } : { IfNoneMatch: '*' }),
          }));
          return views + 1;
        } catch (error) {
          if (error.$metadata?.httpStatusCode !== 412) throw error;
          await new Promise(resolve => setTimeout(resolve, 25 * (attempt + 1)));
        }
      }
      throw new Error('View count is temporarily busy.');
    },
    async put(id, file, size, name, retentionDays, passwordVerifier) {
      // The converted file already exists. Compute the header without buffering a whole movie.
      const checksum = createHash('md5');
      for await (const chunk of createReadStream(file)) checksum.update(chunk);
      const body = createReadStream(file);
      try {
        await client.send(new PutObjectCommand({
          ...target(id), Body: body, ContentLength: size, ContentMD5: checksum.digest('base64'),
          ContentType: 'video/mp4', CacheControl: 'private, no-store',
          Metadata: { name: encodeURIComponent(name), retentiondays: String(retentionDays),
            ...(passwordVerifier ? { passwordverifier: passwordVerifier } : {}) },
        }));
      } catch (error) {
        const known = ['AccessDenied', 'BadDigest', 'InvalidRequest', 'InvalidArgument', 'InternalError',
          'NoSuchBucket', 'NotImplemented', 'SignatureDoesNotMatch', 'TimeoutError'];
        const status = error.$metadata?.httpStatusCode;
        console.error('R2 upload failed', Number.isInteger(status) ? status : 0,
          known.includes(error.name) ? error.name : 'StorageError');
        throw error;
      } finally {
        body.destroy();
      }
    },
    async remove(id) {
      await client.send(new DeleteObjectCommand(target(id)));
      // Remove the counter only after the media is gone. An unavailable counter
      // must not leave the service charging quota for an already deleted video.
      await client.send(new DeleteObjectCommand(viewsTarget(id))).catch(error => {
        const status = error.$metadata?.httpStatusCode;
        if (status !== 404) console.error('Unable to remove deleted video views:', status);
      });
    },
    async stat(id) {
      try {
        const result = await client.send(new HeadObjectCommand(target(id)));
        return { size: result.ContentLength, uploadedAt: result.LastModified.getTime(), name: result.Metadata?.name ? decodeURIComponent(result.Metadata.name) : null, retentionDays: Number(result.Metadata?.retentiondays), passwordVerifier: result.Metadata?.passwordverifier };
      } catch (error) {
        if (error.$metadata?.httpStatusCode !== 404) throw error;
      }
    },
    playbackUrl(id, expiresIn) {
      return getSignedUrl(client, new GetObjectCommand(target(id)), { expiresIn });
    },
    async read(id, start, end) {
      const result = await client.send(new GetObjectCommand({ ...target(id), Range: 'bytes=' + start + '-' + end }));
      return result.Body;
    },
  };
}
