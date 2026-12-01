import { getBrasiliaServiceDate } from '../tickets/service.js';
import type { QueueOperationsRepositoryPort } from './types.js';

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
}
