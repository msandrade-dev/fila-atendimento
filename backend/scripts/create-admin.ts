import { createInterface } from 'node:readline/promises';
import { stdin, stdout } from 'node:process';
import { loadConfig } from '../src/config/env.js';
import { runMigrations } from '../src/database/migrations.js';
import { createDatabasePool } from '../src/database/pool.js';
import {
  AttendantConflictError,
  AttendantValidationError,
} from '../src/modules/attendants/errors.js';
import { AttendantRepository } from '../src/modules/attendants/repository.js';
import { AttendantService } from '../src/modules/attendants/service.js';

async function ask(question: string): Promise<string> {
  const prompt = createInterface({ input: stdin, output: stdout });
  try {
    return await prompt.question(question);
  } finally {
    prompt.close();
  }
}

function askHidden(question: string): Promise<string> {
  if (!stdin.isTTY) {
    return Promise.reject(
      new Error('A criação do administrador exige um terminal interativo'),
    );
  }

  stdout.write(question);
  stdin.setRawMode(true);
  stdin.resume();

  return new Promise((resolve, reject) => {
    let value = '';
    const finish = (error?: Error): void => {
      stdin.setRawMode(false);
      stdin.pause();
      stdin.removeListener('data', onData);
      stdout.write('\n');
      if (error) {
        reject(error);
      } else {
        resolve(value);
      }
    };
    const onData = (chunk: Buffer): void => {
      for (const character of chunk.toString('utf8')) {
        if (character === '\u0003') {
          finish(new Error('Operação cancelada'));
          return;
        }
        if (character === '\r' || character === '\n') {
          finish();
          return;
        }
        if (character === '\u007f' || character === '\b') {
          value = [...value].slice(0, -1).join('');
        } else {
          value += character;
        }
      }
    };
    stdin.on('data', onData);
  });
}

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
