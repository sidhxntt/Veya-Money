import { randomUUID } from 'node:crypto';
import request from 'supertest';
import { createApp } from '../src/app.js';

export const app = createApp();
export const api = () => request(app);
export const uuid = () => randomUUID();

let n = 0;
/** A fresh +91 number per call, so tests never share an account. */
export const newPhone = () => `9${String(Date.now()).slice(-6)}${String(n++).padStart(3, '0')}`;

export async function signIn(phone = newPhone(), name?: string) {
  await api().post('/v1/auth/otp/request').send({ phone }).expect(200);
  const res = await api().post('/v1/auth/otp/verify').send({ phone, code: '123456' }).expect(200);
  const auth = { Authorization: `Bearer ${res.body.accessToken as string}` };
  if (name) await api().patch('/v1/me').set(auth).send({ name }).expect(200);
  return { auth, userId: res.body.user.id as string, refreshToken: res.body.refreshToken as string, phone, body: res.body };
}
