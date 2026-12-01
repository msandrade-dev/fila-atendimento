import { createHash, randomBytes } from 'node:crypto';
import { TicketUnauthorizedError, TicketValidationError } from './errors.js';
import type { Ticket, TicketRepositoryPort } from './types.js';

export function hashAccessToken(token: string): string {
  return createHash('sha256').update(token).digest('hex');
}

export function generateAccessToken(): string {
  return randomBytes(32).toString('base64url');
}

export function getBrasiliaServiceDate(now: Date = new Date()): string {
  const parts = new Intl.DateTimeFormat('en-US', {
    timeZone: 'America/Sao_Paulo',
    year: 'numeric',
    month: '2-digit',
    day: '2-digit',
  }).formatToParts(now);

  const values = new Map(parts.map((part) => [part.type, part.value]));
  return `${values.get('year')}-${values.get('month')}-${values.get('day')}`;
}

export class TicketService {
  constructor(
    private readonly repository: TicketRepositoryPort,
    private readonly now: () => Date = () => new Date(),
  ) {}

  async create(
    queueId: string,
    customerName: unknown,
  ): Promise<{
    ticket: Ticket;
    accessToken: string;
  }> {
    if (typeof customerName !== 'string') {
      throw new TicketValidationError('O nome do cliente é obrigatório');
    }

    const normalizedName = customerName.trim();
    if (!normalizedName) {
      throw new TicketValidationError('O nome do cliente não pode ser vazio');
    }

    const accessToken = generateAccessToken();
    const ticket = await this.repository.create(
      queueId,
      normalizedName,
      getBrasiliaServiceDate(this.now()),
      hashAccessToken(accessToken),
    );

    return { ticket, accessToken };
  }

  async findByAuthorization(
    authorization: string | undefined,
  ): Promise<Ticket> {
    const token = extractBearerToken(authorization);
    const ticket = await this.repository.findByTokenHash(
      hashAccessToken(token),
    );

    if (!ticket) {
      throw new TicketUnauthorizedError();
    }

    return ticket;
  }

  async cancelByAuthorization(
    authorization: string | undefined,
  ): Promise<Ticket> {
    const token = extractBearerToken(authorization);

    const ticket = await this.repository.cancelByTokenHash(
      hashAccessToken(token),
    );
    if (!ticket) {
      throw new TicketUnauthorizedError();
    }
    return ticket;
  }
}

export function extractBearerToken(authorization: string | undefined): string {
  if (!authorization) {
    throw new TicketUnauthorizedError();
  }

  const match = /^Bearer ([^\s]+)$/.exec(authorization);
  if (!match?.[1]) {
    throw new TicketUnauthorizedError();
  }

  return match[1];
}
