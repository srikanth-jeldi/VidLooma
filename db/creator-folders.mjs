import { randomUUID } from 'node:crypto';
import { CreatorAuthError } from './creator-auth.mjs';

const idPattern = /^[a-f0-9]{8}(?:-[a-f0-9]{4}){3}-[a-f0-9]{12}$/i;
const folderColumns = 'id, name, parent_id AS parentId, channel_id AS channelId, created_at_ms AS createdAt';

function validateId(value, message) {
  if (typeof value !== 'string' || !idPattern.test(value)) {
    throw new CreatorAuthError(400, message);
  }
  return value.toLowerCase();
}

export function createCreatorFolders(db) {
  return {
    async listFolders(creatorId) {
      return await db.query(
        'SELECT f.id, f.name, f.parent_id AS parentId, f.channel_id AS channelId, f.created_at_ms AS createdAt ' +
        'FROM folders AS f JOIN channels AS c ON c.id = f.channel_id ' +
        'WHERE c.creator_id = ? ORDER BY f.name, f.id',
        [creatorId],
      );
    },

    async addFolder(creatorId, { name: inputName, parentId: inputParentId = null }) {
      const name = typeof inputName === 'string' ? inputName.trim() : '';
      if (!name || name.length > 120 || /[\u0000-\u001f\u007f]/.test(name)) {
        throw new CreatorAuthError(400, 'Enter a folder name up to 120 characters.');
      }

      const parentId = inputParentId === null ? '' : validateId(inputParentId, 'Select a valid parent folder.');
      const ownedChannel =
        'FROM channels AS c WHERE c.creator_id = ? AND ' +
        "(? = '' OR EXISTS (SELECT 1 FROM folders AS p WHERE p.id = ? AND p.channel_id = c.id))";
      const channelParams = [creatorId, parentId, parentId];
      const [folder] = await db.query(
        'INSERT INTO folders (id, channel_id, parent_id, name, created_at_ms) ' +
        "SELECT ?, c.id, NULLIF(?, ''), ?, ? " + ownedChannel +
        ' ORDER BY c.id LIMIT 1 ON CONFLICT DO NOTHING RETURNING ' + folderColumns,
        [randomUUID(), parentId, name, Date.now(), ...channelParams],
      );
      if (folder) return folder;

      const [channel] = await db.query('SELECT c.id ' + ownedChannel + ' LIMIT 1', channelParams);
      if (channel) throw new CreatorAuthError(409, 'A folder with that name already exists here.');
      throw new CreatorAuthError(404, parentId ? 'Parent folder is unavailable.' : 'Creator channel is unavailable.');
    },

    async removeFolder(creatorId, inputId) {
      const id = validateId(inputId, 'Select a valid folder.');
      const owner =
        'id = ? AND channel_id IN (SELECT id FROM channels WHERE creator_id = ?)';
      const params = [id, creatorId];
      const [deleted] = await db.query(
        'DELETE FROM folders WHERE ' + owner +
        ' AND NOT EXISTS (SELECT 1 FROM folders AS child WHERE child.channel_id = folders.channel_id AND child.parent_id = folders.id)' +
        ' AND NOT EXISTS (SELECT 1 FROM media_items AS m WHERE m.channel_id = folders.channel_id AND m.folder_id = folders.id)' +
        ' RETURNING id',
        params,
      );
      if (deleted) return true;

      const [folder] = await db.query('SELECT id FROM folders WHERE ' + owner, params);
      if (folder) throw new CreatorAuthError(409, 'Move the files and folders out before deleting this folder.');
      throw new CreatorAuthError(404, 'Folder is unavailable.');
    },

    async moveVideo(creatorId, inputVideoId, inputFolderId) {
      const videoId = validateId(inputVideoId, 'Select a valid video.');
      const folderId = inputFolderId === null ? '' : validateId(inputFolderId, 'Select a valid folder.');
      const [media] = await db.query(
        "UPDATE media_items SET folder_id = NULLIF(?, '') " +
        'WHERE id = ? AND channel_id IN (SELECT id FROM channels WHERE creator_id = ?) ' +
        "AND (? = '' OR EXISTS (SELECT 1 FROM folders AS f WHERE f.id = ? AND f.channel_id = media_items.channel_id)) " +
        'RETURNING id, folder_id AS folderId',
        [folderId, videoId, creatorId, folderId, folderId],
      );
      if (!media) throw new CreatorAuthError(404, 'Video or folder is unavailable.');
      return media;
    },
  };
}
