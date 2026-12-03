import type { TicketStatus } from '../tickets/types.js';

export interface OperationalTicket {
  id: string;
  queueId: string;
  customerName: string;
  ticketNumber: number;
  serviceDate: string;
  status: TicketStatus;
  createdAt: string;
  calledAt: string | null;
  startedAt: string | null;
  completedAt: string | null;
  noShowAt: string | null;
  calledByAttendantId: string | null;
  startedByAttendantId: string | null;
  completedByAttendantId: string | null;
  noShowByAttendantId: string | null;
  /** Link da reunião; preenchido somente com o ticket CALLED ou IN_SERVICE. */
  meetingUrl: string | null;
  meetingUrlUpdatedAt: string | null;
}

export interface MeetingLinkAudit {
  ticketId: string;
  meetingUrl: string;
  meetingUrlUpdatedAt: string;
  meetingUrlUpdatedBy: string;
}

export interface QueueOperationsRepositoryPort {
  findQueueTickets(
    queueId: string,
    serviceDate: string,
  ): Promise<OperationalTicket[]>;
  callNext(
    queueId: string,
    serviceDate: string,
    attendantId: string,
  ): Promise<OperationalTicket | null>;
  start(ticketId: string, attendantId: string): Promise<OperationalTicket>;
  complete(ticketId: string, attendantId: string): Promise<OperationalTicket>;
  noShow(ticketId: string, attendantId: string): Promise<OperationalTicket>;
  updateMeetingLink(
    ticketId: string,
    meetingUrl: string,
    attendantId: string,
  ): Promise<MeetingLinkAudit>;
}
