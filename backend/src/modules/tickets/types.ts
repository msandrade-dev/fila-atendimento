export const ticketStatuses = [
  'WAITING',
  'CALLED',
  'IN_SERVICE',
  'COMPLETED',
  'CANCELLED',
  'NO_SHOW',
] as const;

export type TicketStatus = (typeof ticketStatuses)[number];

export interface Ticket {
  id: string;
  queueId: string;
  queueName: string;
  customerName: string;
  ticketNumber: number;
  serviceDate: string;
  status: TicketStatus;
  position: number | null;
  createdAt: string;
  meetingUrl: string | null;
  meetingUrlUpdatedAt: string | null;
}

export interface CreateTicketInput {
  queueId: string;
  customerName: string;
}

export interface TicketRepositoryPort {
  create(
    queueId: string,
    customerName: string,
    serviceDate: string,
    tokenHash: string,
  ): Promise<Ticket>;
  findByTokenHash(tokenHash: string): Promise<Ticket | null>;
  cancelByTokenHash(tokenHash: string): Promise<Ticket | null>;
}
