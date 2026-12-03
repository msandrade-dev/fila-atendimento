import { AttendantNotFoundError, AttendantValidationError } from './errors.js';
import { hashPassword, verifyPassword } from '../auth/crypto.js';
import type {
  Attendant,
  AttendantRepositoryPort,
  UpdateAttendantRecord,
} from './types.js';

export interface CreateAttendantInput {
  name: unknown;
  email: unknown;
  password: unknown;
  role: unknown;
}

export interface UpdateAttendantInput {
  name?: unknown;
  email?: unknown;
  isActive?: unknown;
}

export class AttendantService {
  constructor(private readonly repository: AttendantRepositoryPort) {}

  async create(input: CreateAttendantInput): Promise<Attendant> {
    const name = normalizeName(input.name);
    const email = normalizeEmail(input.email);
    const password = validatePassword(input.password);
    if (input.role !== 'ATTENDANT') {
      throw new AttendantValidationError(
        'Este endpoint permite criar somente atendentes',
      );
    }

    return this.repository.create({
      name,
      email,
      passwordHash: await hashPassword(password),
      role: 'ATTENDANT',
    });
  }

  async provisionInitialAdmin(input: {
    name: unknown;
    email: unknown;
    password: unknown;
  }): Promise<Attendant> {
    const name = normalizeName(input.name);
    const email = normalizeEmail(input.email);
    const password = validatePassword(input.password);
    return this.repository.createInitialAdmin({
      name,
      email,
      passwordHash: await hashPassword(password),
      role: 'ADMIN',
    });
  }

  findAll(): Promise<Attendant[]> {
    return this.repository.findAll();
  }

  async update(id: string, input: UpdateAttendantInput): Promise<Attendant> {
    const normalized: UpdateAttendantRecord = {};
    if (input.name !== undefined) {
      normalized.name = normalizeName(input.name);
    }
    if (input.email !== undefined) {
      normalized.email = normalizeEmail(input.email);
    }
    if (input.isActive !== undefined) {
      if (typeof input.isActive !== 'boolean') {
        throw new AttendantValidationError('O estado ativo deve ser booleano');
      }
      normalized.isActive = input.isActive;
    }
    if (Object.keys(normalized).length === 0) {
      throw new AttendantValidationError(
        'Informe ao menos um campo para atualizar',
      );
    }

    const attendant = await this.repository.update(id, normalized);
    if (!attendant) {
      throw new AttendantNotFoundError();
    }
    return attendant;
  }

  /**
   * O próprio funcionário troca a senha informando a atual. A sessão usada
   * na troca continua ativa; as demais são encerradas.
   */
  async changeOwnPassword(input: {
    attendantId: string;
    sessionId: string;
    currentPassword: unknown;
    newPassword: unknown;
  }): Promise<void> {
    const credentials = await this.repository.findCredentialsById(
      input.attendantId,
    );
    if (!credentials) {
      throw new AttendantNotFoundError();
    }
    // A senha errada responde 400, e não 401: a sessão continua válida.
    if (
      typeof input.currentPassword !== 'string' ||
      !(await verifyPassword(input.currentPassword, credentials.passwordHash))
    ) {
      throw new AttendantValidationError('Senha atual incorreta');
    }
    const newPassword = validatePassword(input.newPassword);
    if (await verifyPassword(newPassword, credentials.passwordHash)) {
      throw new AttendantValidationError(
        'A nova senha deve ser diferente da atual',
      );
    }

    const updated = await this.repository.updatePassword(
      credentials.id,
      await hashPassword(newPassword),
      input.sessionId,
    );
    if (!updated) {
      throw new AttendantNotFoundError();
    }
  }

  /**
   * O administrador define uma senha provisória para outro funcionário.
   * Todas as sessões desse funcionário são encerradas.
   */
  async resetPassword(input: {
    actorId: string;
    attendantId: string;
    newPassword: unknown;
  }): Promise<void> {
    if (input.actorId === input.attendantId) {
      throw new AttendantValidationError(
        'Para trocar a sua própria senha, use "Alterar minha senha"',
      );
    }
    const newPassword = validatePassword(input.newPassword);
    const updated = await this.repository.updatePassword(
      input.attendantId,
      await hashPassword(newPassword),
      null,
    );
    if (!updated) {
      throw new AttendantNotFoundError();
    }
  }

  /**
   * Recuperação de emergência pelo terminal do servidor
   * (`npm run admin:reset-password`), para quando nenhum administrador
   * consegue entrar. Aceita somente contas de administrador.
   */
  async resetAdminPasswordByEmail(input: {
    email: unknown;
    newPassword: unknown;
  }): Promise<Attendant> {
    const email = normalizeEmail(input.email);
    const newPassword = validatePassword(input.newPassword);
    const credentials = await this.repository.findCredentialsByEmail(email);
    if (!credentials || credentials.role !== 'ADMIN') {
      throw new AttendantNotFoundError();
    }
    const updated = await this.repository.updatePassword(
      credentials.id,
      await hashPassword(newPassword),
      null,
    );
    if (!updated) {
      throw new AttendantNotFoundError();
    }
    return updated;
  }
}

function normalizeName(value: unknown): string {
  if (typeof value !== 'string') {
    throw new AttendantValidationError('O nome é obrigatório');
  }
  const name = value.trim();
  if (!name || name.length > 120) {
    throw new AttendantValidationError(
      'O nome deve ter entre 1 e 120 caracteres',
    );
  }
  return name;
}

function normalizeEmail(value: unknown): string {
  if (typeof value !== 'string') {
    throw new AttendantValidationError('O e-mail é obrigatório');
  }
  const email = value.trim().toLowerCase();
  if (email.length > 254 || !/^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(email)) {
    throw new AttendantValidationError('Informe um e-mail válido');
  }
  return email;
}

function validatePassword(value: unknown): string {
  if (typeof value !== 'string' || value.length < 12 || value.length > 128) {
    throw new AttendantValidationError(
      'A senha deve ter entre 12 e 128 caracteres',
    );
  }
  if (!value.trim()) {
    throw new AttendantValidationError(
      'A senha não pode conter somente espaços',
    );
  }
  return value;
}
