import { AppError } from './errors.js';
import { DEFAULT_ROLE, getRole } from './roles.js';

const ID_RE = /^[A-Za-z0-9_-]{1,64}$/;
const CLIENT_RE = /^[A-Za-z0-9_-]{8,64}$/;
const DATA_URL_RE = /^data:image\/(png|jpe?g|webp|gif);base64,([A-Za-z0-9+/=]+)$/;

export function validateClientId(value) {
  if (typeof value !== 'string' || !CLIENT_RE.test(value)) {
    throw new AppError(400, 'BAD_CLIENT_ID', 'Не передан корректный заголовок X-Client-Id');
  }
  return value;
}

export function validateConversationId(value) {
  if (typeof value !== 'string' || !ID_RE.test(value)) {
    throw new AppError(400, 'BAD_CONVERSATION_ID', 'Некорректный conversationId');
  }
  return value;
}

/** Проверка тела POST /api/chat. Возвращает очищенные значения. */
export function validateChatBody(body, config) {
  if (body === null || typeof body !== 'object' || Array.isArray(body)) {
    throw new AppError(400, 'BAD_REQUEST', 'Тело запроса должно быть JSON-объектом');
  }
  const { message, conversationId, role, image } = body;
  if (typeof message !== 'string') {
    throw new AppError(400, 'BAD_MESSAGE', 'Поле message обязательно и должно быть строкой');
  }
  const text = message.trim();
  if (!text) throw new AppError(400, 'EMPTY_MESSAGE', 'Сообщение не может быть пустым');
  if (text.length > config.maxMessageChars) {
    throw new AppError(
      400,
      'MESSAGE_TOO_LONG',
      `Сообщение длиннее ${config.maxMessageChars} символов`,
    );
  }
  const convId = conversationId === undefined ? undefined : validateConversationId(conversationId);

  let roleId;
  if (role !== undefined) {
    if (typeof role !== 'string' || !getRole(role)) {
      throw new AppError(400, 'BAD_ROLE', 'Неизвестная роль помощника');
    }
    roleId = role;
  }

  let img = null;
  if (image !== undefined && image !== null) {
    const m = typeof image === 'string' ? DATA_URL_RE.exec(image) : null;
    if (!m) {
      throw new AppError(400, 'BAD_IMAGE', 'Изображение: ожидается data URL (png/jpeg/webp/gif)');
    }
    const bytes = Math.floor((m[2].length * 3) / 4);
    if (bytes > config.maxImageBytes) {
      throw new AppError(413, 'IMAGE_TOO_LARGE', 'Изображение слишком большое');
    }
    img = image;
  }
  return { text, conversationId: convId, role: roleId ?? null, image: img, defaultRole: DEFAULT_ROLE };
}
