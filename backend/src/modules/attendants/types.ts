export const attendantRoles = ['ADMIN', 'ATTENDANT'] as const;

export type AttendantRole = (typeof attendantRoles)[number];

export interface Attendant {
  id: string;
  name: string;
  email: string;
  role: AttendantRole;
  isActive: boolean;
  createdAt: string;
  updatedAt: string;
}

export interface AttendantCredentials extends Attendant {
  passwordHash: string;
}

export interface CreateAttendantRecord {
  name: string;
  email: string;
  passwordHash: string;
  role: AttendantRole;
}

export interface UpdateAttendantRecord {
  name?: string;
  email?: string;
  isActive?: boolean;
}

export interface AttendantRepositoryPort {
  findCredentialsByEmail(email: string): Promise<AttendantCredentials | null>;
  create(input: CreateAttendantRecord): Promise<Attendant>;
  createInitialAdmin(input: CreateAttendantRecord): Promise<Attendant>;
  findAll(): Promise<Attendant[]>;
  update(id: string, input: UpdateAttendantRecord): Promise<Attendant | null>;
  findCredentialsById(id: string): Promise<AttendantCredentials | null>;
  /**
   * Grava o novo hash e encerra as sessões ativas do funcionário, exceto
   * `keepSessionId` (a sessão de quem trocou a própria senha), na mesma
   * transação.
   */
  updatePassword(
    id: string,
    passwordHash: string,
    keepSessionId: string | null,
  ): Promise<Attendant | null>;
}
