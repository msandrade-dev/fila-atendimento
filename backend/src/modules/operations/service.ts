import { getBrasiliaServiceDate } from '../tickets/service.js';
import { OperationValidationError } from './errors.js';
import type {
  MeetingLinkAudit,
  QueueOperationsRepositoryPort,
} from './types.js';

export class QueueOperationsService {
  constructor(
    private readonly repository: QueueOperationsRepositoryPort,
    private readonly now: () => Date = () => new Date(),
  ) {}

  findQueueTickets(queueId: string) {
    return this.repository.findQueueTickets(
      queueId,
      getBrasiliaServiceDate(this.now()),
    );
  }

  callNext(queueId: string, attendantId: string) {
    return this.repository.callNext(
      queueId,
      getBrasiliaServiceDate(this.now()),
      attendantId,
    );
  }

  start(ticketId: string, attendantId: string) {
    return this.repository.start(ticketId, attendantId);
  }

  complete(ticketId: string, attendantId: string) {
    return this.repository.complete(ticketId, attendantId);
  }

  noShow(ticketId: string, attendantId: string) {
    return this.repository.noShow(ticketId, attendantId);
  }

  updateMeetingLink(
    ticketId: string,
    meetingUrl: unknown,
    attendantId: string,
  ): Promise<MeetingLinkAudit> {
    return this.repository.updateMeetingLink(
      ticketId,
      validateMeetingUrl(meetingUrl),
      attendantId,
    );
  }
}

export function validateMeetingUrl(value: unknown): string {
  if (typeof value !== 'string' || value.trim() === '') {
    throw new OperationValidationError('Informe uma URL do Google Meet válida');
  }

  let url: URL;
  try {
    url = new URL(value.trim());
  } catch {
    throw new OperationValidationError('Informe uma URL do Google Meet válida');
  }

  if (
    url.protocol !== 'https:' ||
    url.hostname !== 'meet.google.com' ||
    url.username !== '' ||
    url.password !== ''
  ) {
    throw new OperationValidationError('Informe uma URL do Google Meet válida');
  }

  return url.toString();
}
