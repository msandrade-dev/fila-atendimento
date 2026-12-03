import { stdout } from 'node:process';
import { loadConfig } from '../src/config/env.js';
import { runMigrations } from '../src/database/migrations.js';
import { createDatabasePool } from '../src/database/pool.js';
import {
  AttendantNotFoundError,
  AttendantValidationError,
} from '../src/modules/attendants/errors.js';
import { AttendantRepository } from '../src/modules/attendants/repository.js';
import { AttendantService } from '../src/modules/attendants/service.js';
import { ask, askHidden } from './terminal-prompt.js';

/**
 * Recuperação de emergência: redefine a senha de um administrador pelo
 * terminal do servidor, para quando nenhum administrador consegue entrar no
 * aplicativo. Encerra todas as sessões desse administrador.
 */
async function main(): Promise<void> {
  const email = await ask('E-mail do administrador: ');
  const password = await askHidden('Nova senha (não será exibida): ');
  const confirmation = await askHidden('Confirme a nova senha: ');
  if (password !== confirmation) {
    throw new AttendantValidationError('As senhas não conferem');
  }

  const config = loadConfig();
  const pool = createDatabasePool(config.databaseUrl, config.poolMax);
  try {
    await runMigrations(pool);
    const service = new AttendantService(new AttendantRepository(pool));
    const admin = await service.resetAdminPasswordByEmail({
      email,
      newPassword: password,
    });
    stdout.write(
      `Senha de ${admin.name} redefinida. As sessões abertas foram encerradas.\n`,
    );
  } finally {
    await pool.end();
  }
}

main().catch((error: unknown) => {
  if (error instanceof AttendantNotFoundError) {
    console.error('Nenhum administrador cadastrado com este e-mail.');
  } else if (error instanceof AttendantValidationError) {
    console.error(error.message);
  } else if (
    error instanceof Error &&
    error.message === 'Esta operação exige um terminal interativo'
  ) {
    console.error(error.message);
  } else {
    console.error('Não foi possível redefinir a senha do administrador.');
  }
  process.exitCode = 1;
});
