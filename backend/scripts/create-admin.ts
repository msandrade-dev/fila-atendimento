import { stdout } from 'node:process';
import { loadConfig } from '../src/config/env.js';
import { runMigrations } from '../src/database/migrations.js';
import { createDatabasePool } from '../src/database/pool.js';
import {
  AttendantConflictError,
  AttendantValidationError,
} from '../src/modules/attendants/errors.js';
import { AttendantRepository } from '../src/modules/attendants/repository.js';
import { AttendantService } from '../src/modules/attendants/service.js';
import { ask, askHidden } from './terminal-prompt.js';

async function main(): Promise<void> {
  const name = await ask('Nome do administrador: ');
  const email = await ask('E-mail do administrador: ');
  const password = await askHidden('Senha (não será exibida): ');
  const confirmation = await askHidden('Confirme a senha: ');
  if (password !== confirmation) {
    throw new AttendantValidationError('As senhas não conferem');
  }

  const config = loadConfig();
  const pool = createDatabasePool(config.databaseUrl, config.poolMax);
  try {
    await runMigrations(pool);
    const service = new AttendantService(new AttendantRepository(pool));
    await service.provisionInitialAdmin({ name, email, password });
    stdout.write('Administrador criado com sucesso.\n');
  } finally {
    await pool.end();
  }
}

main().catch((error: unknown) => {
  if (
    error instanceof AttendantConflictError ||
    error instanceof AttendantValidationError
  ) {
    console.error(error.message);
  } else {
    console.error('Não foi possível provisionar o administrador.');
  }
  process.exitCode = 1;
});
