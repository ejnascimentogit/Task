# Documentação Técnica — Taskfull

> Este documento descreve o app real deste repositório (`index.html` + `workspace-schema.sql`, publicado no Cloudflare Pages como **"taskfull"** — ver `deploy/wrangler.jsonc`). Não confundir com `documentacao-gestao-implantacao.md`, que documenta o sistema de referência original (`painel-implantacao.html`/`supabase-schema.sql`, o Painel de Implantação da Intelipulse, single-tenant) do qual o Taskfull nasceu. O Taskfull pega a mesma arquitetura (arquivo único, sem build, Supabase direto do navegador, render manual) e adiciona uma camada de **multi-tenant real via workspaces**.

## 1. O que é

Um painel operacional (tarefas, agenda, pendências, "clientes"/entidades com status de saúde, treinamentos) que qualquer pessoa pode usar pra si mesma ou para uma equipe — cada usuário cria um ou mais **workspaces**, escolhe um **perfil** na criação, e convida outras pessoas por código ou e-mail quando o perfil permitir equipe.

- **Arquivo único**: `index.html` (2853 linhas), sem framework, sem build step — mesmo padrão do sistema de referência.
- **Backend**: Supabase (projeto próprio, diferente do projeto `implantation` do Painel de Implantação) — URL e chave publishable/anon ficam hardcoded no topo do `<script>` (linha ~1021), igual ao padrão já usado nos outros projetos: seguro expor a anon key, nunca a `service_role`.
- **Deploy**: Cloudflare Pages, projeto chamado **`taskfull`** (`deploy/wrangler.jsonc`, `assets.directory: "./public"`). `deploy/public/index.html` é uma cópia idêntica do `index.html` da raiz — **sempre que editar o `index.html` da raiz, copiar por cima de `deploy/public/index.html`** antes de publicar (mesmo fluxo de sincronização já usado no Painel de Implantação entre a raiz e `implantation-app/`).

## 2. Diferença central em relação ao sistema de referência: multi-tenant real

O Painel de Implantação (referência) é **single-tenant**: uma instância, um banco, uma equipe, RLS permissiva (`using (true)`) coberta só pela tela de login. O Taskfull precisa hospedar **múltiplos usuários/equipes desconhecidas entre si no mesmo banco**, então:

- Toda tabela de domínio ganhou uma coluna `workspace_id`, e a **RLS é real** (`workspace-schema.sql`, seção 5) — baseada em funções `is_member(ws_id)`/`is_admin(ws_id)` que checam `workspace_membros`, não em `using (true)`.
- Não existe mais uma tabela `pessoas` fixa da equipe — quem pertence a um workspace é uma linha em `workspace_membros`, criada por convite (e-mail) ou por código de convite.
- Storage (bucket `atividade-imagens`) segue o mesmo padrão de sempre, mas as policies de insert/delete agora exigem que o primeiro segmento do path seja um `workspace_id` do qual o usuário é membro (`storage.foldername(name)[1]::uuid`) — o app deve sempre gravar em `${workspaceId}/${atividadeId}/${arquivo}`.

## 3. Sistema de Workspaces e Perfis

Cada workspace tem um `perfil_tipo` fixo desde a criação (não muda depois), definido em `PERFIL_LABEL`/`PERFIL_DESC`/`PERFIL_ABAS` (index.html, linhas ~1032-1080):

| perfil (banco) | rótulo na tela | abas visíveis (`PERFIL_ABAS`) | rótulo padrão da entidade central (`ENTIDADE_LABEL_PADRAO`) |
|---|---|---|---|
| `pessoal` | **Pessoal** | Atividades, Agenda, Resumo, Indicadores, Buscar | *(nenhuma — não tem aba de entidades)* |
| `equipe` | **Equipe** | Entidades, Agenda, Pendências, Atividades, Resumo, Indicadores, Lâmina, Buscar | "Clientes" |
| `projeto` | **Gestão de Projeto** | Entidades, Agenda, Pendências, Atividades, Resumo, **Treinamentos**, Indicadores, Lâmina, Buscar | "Projetos" |

Descrições mostradas nos cards de escolha do onboarding (`PERFIL_DESC`):
- Pessoal: "Só suas tarefas e sua agenda pessoal."
- Equipe: "Clientes, agenda, pendências, tarefas e resumo do dia pro time."
- Gestão de Projeto: "Tudo do modo Equipe, mais treinamentos/onboarding por etapas."

**Por que existem 3 e não um perfil único configurável**: o perfil decide, de uma vez, quais abas aparecem na sidebar (`abasAtivas()`/`temAba()`) e o nome da entidade central — em vez de cada workspace precisar configurar manualmente "quero aba de treinamentos, não quero aba de entidades", a pessoa escolhe um pacote pronto na hora de criar. `souSolo()` (`activeWorkspace.perfilTipo === 'pessoal'`) é o helper mais usado pra esconder tudo que depende de uma entidade central (já que o perfil Pessoal não tem `entidades`).

### 3.1 Fluxo de criação (onboarding)

`showOnboarding()` → `criarWorkspace()` (index.html ~1299-1328):
1. Usuário sem nenhum workspace ativo (`loadWorkspaces()` não encontra linha em `workspace_membros`) cai na tela de onboarding.
2. Escolhe um dos 3 cards de perfil (`selecionarPerfilOnboarding`, padrão pré-selecionado: `equipe`) e dá um nome ao workspace.
3. `criarWorkspace()` insere a linha em `workspaces` (`perfil_tipo`, `owner_id`, `entidade_label` já vindo de `ENTIDADE_LABEL_PADRAO[perfil]`).
4. O trigger `handle_new_workspace` (banco) cria automaticamente a linha do criador em `workspace_membros` como `admin`/`ativo` — sem isso ninguém conseguiria inserir a própria linha ali, já que a policy de insert exige já ser admin do workspace (problema de ovo-e-galinha resolvido no trigger, não no client).
5. `seedWorkspaceDefaults(wsId, perfil)` povoa as tabelas de configuração default **só das abas que aquele perfil tem** (`PERFIL_ABAS[perfil]`) — ex. perfil Pessoal não ganha `etapas` (exige aba `entidades`) nem `treinamentos_padrao` (exige aba `treinamentos`), mas ganha `tipos_agendamento` porque *tem* a aba Agenda. `kanban_colunas` é sempre semeada (`DEFAULT_KANBAN_COLUNAS`), já que Atividades é comum aos 3 perfis.

### 3.2 Múltiplos workspaces por usuário

Uma pessoa pode pertencer a vários workspaces (ex. um "Pessoal" próprio + um "Equipe" da empresa) — `loadWorkspaces()` carrega todos onde ela tem `workspace_membros.status = 'ativo'`, e `renderWsSwitcher()` desenha o seletor no topo (nome + tag do perfil) com um item "+ Criar novo workspace" que reabre o onboarding. O último workspace acessado fica salvo em `localStorage` (`ws_active_id`) e é restaurado no próximo login; se não existir mais (removido/sem acesso), cai no primeiro da lista.

## 4. Membros, papéis e convites

- **Papéis**: `admin` ou `membro` (`workspace_membros.role`). Quem cria o workspace vira admin automaticamente; só admin pode: renomear o workspace, trocar cores, mudar o modo de código de entidade, gerar novo código de convite, convidar por e-mail, remover membro, promover/rebaixar outro membro (`alternarRoleMembro`). Um admin não pode alterar o próprio papel nem se remover pela lista (`souEu` bloqueia essas ações no próprio card).
- **Dois caminhos de convite**, ambos guardados na mesma tabela `workspace_membros`:
  1. **Por e-mail** (`convidarPorEmail`): insere uma linha com `status='pendente'`, `user_id=null`. Quando essa pessoa se cadastra (trigger `activate_pending_invites`, `after insert on auth.users`) ou já tinha conta e loga depois (RPC `accept_pending_invites`, chamada em todo `afterAuth()`), a linha vira `status='ativo'` e ganha o `user_id`. Cobre os dois casos: convidar quem ainda não tem conta, e convidar quem já tem.
  2. **Por código de convite** (`invite_code`, 8 caracteres, gerado automaticamente na criação do workspace e regenerável por um admin em Configurações — `regenerarCodigoConvite`, invalida o código anterior). Quem recebe o código digita em "Você tem um código de convite?" no cadastro; se a conta ainda não existir, o código fica em `localStorage` (`ws_pending_invite_code`) até o signup completar, e só então `entrarComCodigoPendente()` chama a RPC `join_workspace_by_code`. A função é `security definer` de propósito — não dá pra validar "o usuário realmente tem o código certo" só com uma policy de insert direto na tabela, então a validação (existe workspace com esse código?) vive dentro da função.
- **Erro amigável de e-mail duplicado**: tentar convidar um e-mail já convidado/membro do mesmo workspace bate na constraint única `(workspace_id, lower(email))` — `mensagemErroAmigavel()` traduz o código Postgres `23505` pra "Esse e-mail já foi convidado ou já é membro deste workspace." em vez de mostrar o erro cru do Postgres.

## 5. Modelo de dados (o que muda em relação ao sistema de referência)

Tabelas e nomes de coluna equivalentes ao Painel de Implantação, mas renomeados de forma genérica (o domínio deixou de ser fixo em "clientes de implantação"):

| Taskfull | Equivalente na referência | Observação |
|---|---|---|
| `entidades` | `clientes` | campo `nome` genérico; rótulo exibido na tela vem de `workspace.entidade_label` (ex. "Clientes" no perfil Equipe, "Projetos" no perfil Gestão de Projeto) |
| `contatos_entidade` | `contatos_cliente` | mesma ideia (lista dinâmica de contatos) |
| `pendencias.responsavel` | idem | valores mudaram de `cliente`/`rscrm` pra **`entidade`/`equipe`** — genérico, não amarrado à Intelipulse |
| `agendamentos.entidade_id/entidade_nome` | `cliente_id/cliente_nome` | mesmo padrão soft-reference |
| `atividades.entidade_nome` | `atividades.cliente_nome` | idem, ainda texto livre obrigatório |
| `kanban_colunas` | `KANBAN_COLUMNS` (fixo no código, no sistema de referência) | **virou tabela editável por workspace** — cada workspace pode ter suas próprias raias além da fixa "Concluído" (`COLUNA_CONCLUIDA`, sempre reservada/fixa no app, nunca vive na tabela, por causa da regra de resolução obrigatória + histórico automático) |
| `agendamentos.atividade_id` | não existe na referência | liga um agendamento à atividade criada a partir dele (botão "Criar Atividade" no modal), evita duplicar o mesmo assunto ao converter reunião em tarefa. Ao criar, um aviso (toast, `avisoToast`) informa a atividade e a coluna, com o botão "Ver no quadro" |

**Agenda: próximo agendamento (2026-10-15).** No Calendário, passar o mouse num dia sem compromisso mostra "+ Novo agendamento" (clicar no dia já abria o modal; clicar num compromisso edita). No modal de Agendamento, quando a entidade digitada é cadastrada, aparece a caixa **Próximo agendamento** (data, hora e título opcional, padrão "Retorno: <título>"); ao Salvar ou Criar Atividade, cria um segundo agendamento para o cliente (mesmo tipo e responsável) e avisa com toast; a caixa também informa se já existe agendamento futuro. Não altera `entidades.proximo_contato` (nem todo agendamento é contato).

Todas ganharam `workspace_id` (FK cascade) e entram nos `select` de `loadWorkspaceData()` sempre filtradas por `eq('workspace_id', wid)` — carregamento é 100% por workspace ativo, trocar de workspace refaz esse load inteiro (`selectWorkspace()`).

## 6. Regras de negócio específicas do Taskfull (sem equivalente na referência)

- **Código automático de entidade** (`workspaces.codigo_automatico`, boolean por workspace, configurável em Configurações → "Código de \<Entidade\>"): quando ligado, o campo código no formulário de nova entidade vem pré-preenchido e **somente leitura** com `proximoCodigoAutomatico()` (maior código numérico existente + 1); quando desligado, é digitação livre (sujeita à constraint única `(workspace_id, codigo)` — erro amigável via `mensagemErroAmigavel(..., 'codigo-entidade')`).
- **Identidade visual por workspace**: `cor_destaque` e `cor_fundo` são colunas do próprio workspace (não uma preferência de usuário) — qualquer membro que entra num workspace vê a paleta que o admin configurou ali (`aplicarCorDestaque`/`aplicarCorFundo`, aplicadas via CSS custom properties toda vez que `selectWorkspace()` roda). Diferente disso, tema claro/escuro e a intensidade de contorno de linhas **são preferência pessoal no navegador** (`localStorage`, chaves `ws_app_theme`/`ws_app_borda`), não amarradas a nenhum workspace — trocar de workspace não muda o tema, só a cor de destaque/fundo.
- **Sair vs. excluir workspace**: um membro pode sair de qualquer workspace que não seja o único do qual é admin (policy `"sair do workspace"`, delete direto por `user_id = auth.uid()`); excluir o workspace inteiro (cascade em tudo) é exclusivo de admin (`"delete admin workspace"`).
- **`souEu` trava ações destrutivas sobre a própria linha**: no card de cada membro em Configurações, a pessoa consegue editar o próprio nome (input inline) mas não o próprio papel nem se remover — evita um admin acidentalmente se rebaixar/remover e ficar sem acesso de admin ao próprio workspace (se for o único admin).
- **Nome de exibição dos membros (2026-09-21)**: em Configurações → Membros, cada pessoa edita o próprio nome e o **admin** também edita o nome dos outros (`salvarNomeMembro`, atualiza só `workspace_membros.nome`; a policy `update membros admin` já permite). Vale para qualquer perfil (o código não checa `perfil_tipo`), mas só faz diferença em Equipe e Gestão de Projeto, onde há mais de um membro. Quem é convidado por e-mail entra com o nome vazio (o convite grava `nome=''` e o trigger de ativação só preenche `user_id`/`status`), então aparece pelo e-mail nos filtros até alguém preencher. Renomear **não** altera `atividades.responsavel`/`agendamentos.responsavel` já gravados, que guardam o nome como texto.

## 7. Segurança

- A `SUPABASE_URL`/chave no topo do `index.html` é a **publishable/anon key** do projeto Supabase deste app (projeto próprio, diferente do `implantation`) — segura de expor num arquivo público, nunca a `service_role`.
- RLS é a defesa real aqui (diferente da referência, que documenta RLS permissiva como dívida técnica aceitável) — é obrigatória porque o mesmo banco hospeda dados de workspaces/usuários que não se conhecem entre si.
- Convite por código (`invite_code`) funciona como uma senha de baixa entropia (8 caracteres alfanuméricos) — suficiente pra "compartilhar um link com quem eu quero", não pra segredo de alta sensibilidade; quem se preocupar com vazamento do código tem a opção de regenerá-lo a qualquer momento (invalida o anterior).

## 8. Publicação (deploy)

- O projeto Cloudflare `taskfull` está conectado ao GitHub desde 2026-09-21 (Workers Builds): repositório `ejnascimentogit/Task`, branch `master`, diretório raiz `deploy`, comando `npx wrangler deploy`, com token de build próprio. **Todo push no `master` publica sozinho.** Antes disso os deploys eram manuais (`wrangler deploy`).
- Site: `https://taskfull.ejnascimento1.workers.dev`. Esta documentação em formato de página fica em `/docs` (o `/docs.html` redireciona para `/docs`).
- Só `deploy/public/` é publicado: editar o `index.html` da raiz exige copiar por cima de `deploy/public/index.html`.
- **E-mail de confirmação**: o Supabase sem SMTP próprio só entrega e-mail para membros da organização do projeto, então quem se cadastra de fora pode não receber a confirmação. A correção definitiva é configurar SMTP próprio (Brevo ou Resend) em Authentication → SMTP Settings; até lá, confirmar a conta em Authentication → Users → "Confirm user". O convite por e-mail do workspace **não envia e-mail nenhum**: só pré-autoriza o endereço, e o convidado precisa ser avisado por fora.
## 9. Novidades adaptadas do Painel de Implantação (outubro/2026)

Em 04/10/2026 foi analisado o documento `novidades-painel-implantacao-para-taskfull.md` (um mês de evolução do Painel de Implantação da Intelipulse; documento interno, não incluído neste repositório público) e o que fazia sentido foi trazido para o Taskfull, **só incluindo, sem remover nada do que já existia**. O Painel é de uma empresa só; o Taskfull é multiusuário, então tudo foi adaptado (`workspace_id` em toda consulta, RLS por `is_member`, `entidades` no lugar de `clientes`, colunas do Kanban configuráveis por workspace).

### 9.1 O que cada perfil ganhou

| Recurso | Pessoal | Equipe | Gestão de Projeto |
|---|---|---|---|
| **Indicadores** (cards por coluna do Kanban com idade média, barras Criadas × Concluídas por dia/semana/mês, pizza da fila) | sim, sem filtro por pessoa | sim | sim |
| Pizza "em aberto por pessoa" e filtro por pessoa | não (uso individual) | sim | sim |
| **Buscar** (full-text no banco, sem custo) | só atividades | notas, atividades e pendências | notas, atividades e pendências |
| **Lâmina** (visão de reunião, imagem e PDF de página única) | não | sim | sim |
| Pendências: arrastar para reordenar, copiar em texto, flag 🖼 "aparece na Lâmina" | não tem aba de Pendências | sim | sim |
| Resumo do Dia: exportar em imagem/PDF | sim | sim | sim |
| Resumo e Relatório: filtro por cliente/projeto (Relatório também respeita o filtro por pessoa, regra de **união** responsável + participantes) | não | sim | sim |
| Agenda: **hora obrigatória**; "Mostrar concluídos" volta ao padrão ao reabrir a aba | sim | sim | sim |
| Agenda: contatos do cliente aparecem ao agendar (só leitura) | não | sim | sim |
| Atividades: **badge de idade** colorido (cinza até 7 dias, âmbar 8 a 14, vermelho a partir de 15) e "Criado em ... (há N dias)" no modal | sim | sim | sim |
| Filtros de "hoje" (coluna Concluído e Resumo) que **não congelam** se a aba passar da meia-noite aberta | sim | sim | sim |
| **Corretor ortográfico PT-BR** embutido (Typo.js + dicionário Hunspell, carregado sob demanda) em Descrição, Resolução, Observação da agenda, nota do cliente e observação de pendência | sim | sim | sim |
| Botão **🔄 Atualizar** (recarrega do banco sem perder aba nem filtros) | sim | sim | sim |

Detalhes que vale saber:
- **Corretor**: usa uma `<div>` transparente atrás do `<textarea>` com o mesmo texto e sublinha só as palavras erradas. Se o dicionário não carregar (rede/CDN), o campo segue normal, só sem sublinhar. Só marca, não sugere correção.
- **Indicadores** lê `atividades.created_at` (agora carregado como `criadoEm`) e `concluido_em`. Atividades concluídas antes de `concluido_em` existir não entram nas barras.
- **Buscar** diferente do Painel: inclui atividades **em aberto** e concluídas (o Painel só olhava as concluídas), porque aqui a Descrição também guarda informação útil. Mostra se está "em aberto" ou "concluída".
- **Arrastar pendências**: só a alça ⠿ é arrastável (para não atrapalhar selecionar texto no campo de observação). A ordem grava em `pendencias.ordem`.

### 9.2 Banco (aplicado em produção e registrado no fim de `workspace-schema.sql`)

- `pendencias.ordem integer` e `pendencias.mostrar_lamina boolean not null default true` (toda pendência, antiga ou nova, já nasce aparecendo na Lâmina; o fluxo é tirar as exceções).
- `entidades.ultimo_contato_canal text` (reservada para o "contato do dia por canal", ainda sem tela; ver 9.4).
- Função `buscar_workspace(p_workspace_id uuid, p_termo text)`: full-text em português, **sem `security definer` de propósito**, então a RLS (`is_member`) filtra sozinha. Devolve uma linha por resultado (`origem` = `ficha`/`atividade`/`pendencia`), no máximo 3 atividades e 3 pendências por entidade.
- Tabelas `busca_ia_config` e `busca_ia_uso` (estrutura da IA, ver 9.3).

### 9.3 Busca com IA: estrutura pronta, **desligada**

Nada disso gasta nada hoje. Foi deixado pronto porque a chave da Anthropic é do dono do app e valeria para **todos os workspaces de todos os usuários**, então o desenho é mais restrito que o do Painel:

- **`busca_ia_config`** (`workspace_id`, `ativo`, `limite_mensal_usd`): quem liga a IA é **o dono do app pelo SQL Editor**; membros só leem (sem policy de escrita). Um admin de workspace não consegue ligar e gastar a chave sozinho.
- **`busca_ia_uso`**: uma linha por pergunta (tokens e custo estimado). Gravada só pela Edge Function com a service role; membro só lê, para ninguém zerar o contador do limite.
- **`supabase-edge-functions/buscar-ia/index.ts`**: **não está publicada**. Antes de qualquer chamada confere (1) se a pessoa é membro ativo, (2) se o workspace está ligado, (3) se o gasto do mês está abaixo do limite. **Refaz a busca no servidor com o token de quem chamou**: o navegador não manda "contexto", então ninguém usa a chave como chat grátis. Modelo Haiku 4.5.
- **Front-end**: já existe o gancho em `buscarNoWorkspace()` (`buscaIaAtiva()` consulta `busca_ia_config`; se estiver desligado, nada acontece). A resposta apareceria num bloco acima dos cartões; se a IA falhar, os cartões seguem.
- **Para ligar (só quando decidido)**: publicar a função; criar o secret `ANTHROPIC_API_KEY` (conta com limite mensal definido); e, por workspace, `insert into public.busca_ia_config (workspace_id, ativo, limite_mensal_usd) values ('<id>', true, 1.00) on conflict (workspace_id) do update set ativo = true, limite_mensal_usd = excluded.limite_mensal_usd, updated_at = now();`.
- Como o custo da IA do Painel de Implantação e do Taskfull sairia da mesma chave se fosse reaproveitada, a decisão é **ligar por último**, depois de observar como se comporta nas duas plataformas.

### 9.4 Decisões tomadas e o que continua em aberto

- **Contato do dia por canal** (ligação/mensagem/e-mail/reunião): **decidido deixar como está** (não implementado). No Painel mora em cada card de Pendências, mas aqui a aba só lista clientes com pendência aberta, então o check ficaria incoerente. A coluna `entidades.ultimo_contato_canal` já existe, sem tela.
- **Hora obrigatória** na Agenda: **decidido manter nos três perfis**, inclusive Pessoal.
- **Analista responsável**, **previsão de entrega**, **busca dentro da nota**, **"Esqueci minha senha"** e **Cronograma do cliente**: implementados, ver 9.6.
- **Busca com IA**: continua desligada e será a última etapa (seção 9.3).
- **SMTP próprio** (Brevo ou Resend): pendente, configuração do dono do projeto. Sem ele, o e-mail de redefinição de senha só chega para membros da organização do Supabase (seção 8).
- Ideia separada, sem escopo: integração com Instagram.

### 9.5 Outras funcionalidades do período (já em produção, documentadas aqui)

- **Feriados & Datas** (Configurações): feriados nacionais vêm sozinhos da BrasilAPI e aparecem no Calendário da Agenda; estaduais, municipais e datas comerciais ficam numa lista editável por workspace (`feriados_datas`). O botão "🔄 Sincronizar datas comerciais conhecidas" insere as datas de uma lista fixa embutida (`DEFAULT_FERIADOS_COMERCIAIS`) que ainda não estão cadastradas, **depois de uma confirmação do navegador**; feriados nacionais ficam de fora de propósito para não duplicar. Lista atualizada em 01/10/2026 com o **Dia Internacional do Café** (oficial da OIC) e o **Dia do Vendedor**.
- **Calendário mensal** da Agenda com setas, "Hoje" e seletor direto de mês/ano.
- **Observação por pendência** (coluna ao lado da pendência) e **botão "+ Nova atividade" no fim de cada raia** do Kanban.
- **"Criado por"** da atividade é sempre o nome (do workspace) de quem abre o modal, fixo e não editável.
- **Nome de exibição dos membros** editável (o próprio membro e o admin).


---

*Gerado a partir da leitura de `index.html` e `workspace-schema.sql` deste repositório. Se o código mudar, atualizar este documento junto — ele descreve decisões e comportamento, não só estrutura, então fica desatualizado silenciosamente se só o código for editado.*

### 9.6 Cronograma do cliente, analista/previsão, busca na nota e "Esqueci minha senha" (outubro/2026)

**Analista responsável** (perfis Equipe e Gestão de Projeto) e **Previsão de entrega** (só Gestão de Projeto): colunas `entidades.analista_responsavel` (texto) e `entidades.previsao_entrega` (data). A previsão mostra "N dias de projeto" e o prazo restante com cor (ok, atenção até 7 dias, atrasado) na lista, nos cards e em Indicadores. É só aviso visual, nada muda sozinho.

**Busca dentro da nota** (campo da nota do cliente/projeto, estilo Ctrl+F): um campo de busca acima do texto troca a caixa por uma visão somente leitura com as ocorrências marcadas (a atual em cor mais forte), contador "N de M" e setas para navegar. Limpar a busca volta ao campo editável. Como não há corretor ortográfico ativo nessa visão, não há conflito entre os dois overlays.

**Buscar**: cada resultado de atividade agora diz se está **em aberto** (com a coluna) ou **concluída**, em vez de esconder as concluídas.

**"Esqueci minha senha"**: link na tela de login (`resetPasswordForEmail`). Ao abrir o link recebido, o app mostra uma tela própria para digitar a senha nova (evento `PASSWORD_RECOVERY`) antes de entrar. O `redirectTo` aponta para o próprio site. **Depende do SMTP próprio** para chegar a quem não é da organização do Supabase (seção 8).

**Cronograma do cliente (só perfil Gestão de Projeto)**: cada projeto (entidade) tem etapas, itens e checklist (tópicos). O cliente acompanha em `/cronograma` com um login só dele.

- **Aba "Cronograma"** (só no perfil Gestão de Projeto): lista de projetos à esquerda e, para o selecionado, etapas recolhíveis (renomear, bloquear com nota, mover, excluir), itens (nome, responsável cliente/equipe, baseline em texto livre, data de validação, status, escopo) e checklist por item. "Visão do cliente" mostra a tela como o cliente vê, só leitura. "Duplicar cronograma" copia a estrutura de outro projeto (status e datas voltam em branco).
- **Login do cliente**: "Criar login do cliente" (só **administrador do workspace**) chama a Edge Function `cronograma-criar-login`, que gera um **usuário** e uma **senha provisória aleatória**, mostrados uma única vez (com botão de copiar). A conta usa e-mail sintético `usuario@cliente.taskfull.invalid` (nunca recebe mensagem). No primeiro acesso o portal obriga trocar a senha (mínimo 8). Se perder, gera-se uma nova senha.
- **O que o cliente pode alterar**: somente `status`, `baseline` e `data_validacao`, e só nos itens marcados como **do cliente**. Quem define de quem é o item é a equipe.
- **Tabelas** (todas com RLS): `cronograma_acessos` (login por projeto), `cronograma_etapas`, `cronograma_itens`, `cronograma_subitens`, `cronograma_log` (auditoria das alterações feitas pelo cliente). Membros do workspace gerenciam tudo; o cliente só **lê** o próprio projeto.
- **Funções SQL**: `cronograma_entidade_do_usuario()` (de qual projeto é a conta), `cronograma_meu_projeto()`, `cronograma_marcar_senha_trocada()`, `atualizar_item_cronograma_cliente(item, status, baseline, data)` (**único caminho de escrita do cliente**: confere dono e responsável do item, com checagem nula-segura, e grava o log) e `duplicar_cronograma(origem, destino)` (checagem de membro à mão, pois é `security definer`).
- **Endurecimento**: contas de cliente não criam workspace nem entram por código de convite (`join_workspace_by_code` e a policy de inserção em `workspaces`), e o login normal do app redireciona essas contas para `/cronograma`. A Edge Function valida o JWT de quem chamou, confere com o token dele que é admin do workspace e que o perfil é Gestão de Projeto, e só então usa a service role. Fonte em `supabase-edge-functions/cronograma-criar-login/index.ts`.
- **Portal**: arquivo `deploy/public/cronograma.html` (servido em `/cronograma`), com tema claro/escuro, percentuais por etapa e geral, e atualização otimista com reversão se o banco recusar.

### 9.7 Visual novo e Estúdio de Temas (outubro/2026)

- **Visual v2**: cantos maiores, sombras suaves, números e títulos em Bricolage Grotesque (texto corrido segue em Inter); o contorno continua obedecendo ao slider de Aparência. Feito em CSS, num bloco "Visual v2" no fim do `<style>` do `index.html` (e no `cronograma.html`): nenhum comportamento mudou e nenhuma tela perdeu função. O menu lateral usa variáveis próprias (`--sb-*`), o que permite menu claro. Vale para os três perfis (Pessoal, Equipe e Gestão de Projeto), porque todas as telas usam as mesmas variáveis de cor. Ficam fixas de propósito: a Lâmina e o relatório (para a imagem/PDF saírem iguais em qualquer tema) e as cores com significado (vermelho de urgente/atrasado, âmbar de atenção, as 4 etiquetas das atividades).
- **Estúdio de Temas**: em Aparência (rodapé do menu), o botão **"🎨 Temas e cores"** abre um painel lateral. As mudanças aparecem no app na hora; **Aplicar** guarda e **Cancelar** (ou Esc) volta ao que estava. Tem: (1) galeria de 12 temas prontos filtrável por clima (Calmo, Energético, Sério, Acolhedor): Clássico (padrão), Névoa, Sálvia, Oceano, Marinho e laranja, Uva e limão, Lavanda, Pêssego, Areia, Grafite e âmbar, Tropical e Alto contraste; (2) **círculo cromático** (arraste a cor base) com harmonias (uma cor, vizinhas 30°, complementar suave 150°, complementar 180°, tríade 120°), intensidade e menu claro ou escuro; (3) **ajuste fino** de destaque e fundo (os mesmos campos de Configurações, mas pessoais); (4) **teste de contraste** dos pares principais (mínimo 4,5, WCAG AA) no modo que está na tela; (5) "Guardar como meu tema".
- **Como funciona**: `gerarTema(p, escuro)` calcula as cores do tema para o modo claro e o escuro, já clareando ou escurecendo o que ficaria abaixo de 4,5:1; `aplicarTema` escreve um `<style id="tema-usuario">` com as variáveis dos dois modos (por isso o modo escuro continua independente e não precisa reaplicar nada). A cópia do CSS fica em `localStorage` (`ws_app_tema_css`) e um script no `<head>` a injeta antes de pintar a tela (sem piscar); o tema em si fica em `ws_app_tema` e os temas guardados em `ws_app_temas_meus`. Tema Clássico sem ajuste = nenhum `<style>` (visual padrão). O portal `/cronograma` injeta o mesmo CSS.
- **É preferência pessoal** (navegador), igual ao modo escuro: não depende de perfil nem de workspace e não afeta as outras pessoas. A **Cor de Destaque/Cor de Fundo do workspace** (Configurações, só admin) continua existindo e valendo por cima do destaque do tema (estilo inline); o estúdio avisa quando o workspace tem destaque próprio. Quando o workspace não tem cor própria, `aplicarCorDestaque` remove o estilo inline para o tema valer.
- **Contraste**: todos os 12 temas, nos modos claro e escuro, foram testados por cálculo WCAG (texto, texto secundário, botão de destaque, link/selo, texto do menu, rótulo do menu e item ativo) e passam de 4,5:1. Sobre cores: o azul é a cor preferida com mais frequência entre culturas, mas não é universal; para pessoas mais velhas pesa o contraste, não o tom; matiz e saturação quase não mudam a leitura (quem manda é a luminância). Por isso a escolha é da pessoa e todas as opções mantêm contraste alto.
- **Tema novo na galeria**: acrescentar a entrada em `TEMAS` (h, s, harm, menu, e opcionalmente `accHex`) e rodar a conferência de contraste. Não é preciso mexer em CSS.

### 9.8 Layout v3: telas no estilo dos protótipos (outubro/2026)

As telas passaram a seguir os protótipos aprovados pelo Edimilson, só com mudança de marcação e estilo (dados e ações são os mesmos), nos três perfis:
- **Menu lateral**: ícones desenhados (SVG, herdam a cor do tema) no lugar dos emojis.
- **Atividades**: legenda das etiquetas, ponto colorido em cada coluna, iniciais da pessoa no filtro e nos cartões.
- **Agenda**: dia com rótulo "Hoje" e contagem de compromissos, linha com hora grande, faixa colorida por tipo (cor por posição do tipo, `corDoTipo()`), chip do tipo e iniciais do responsável; os modos Cards e Calendário acompanham.
- **Resumo do Dia**: painel de blocos acima do texto para copiar (`renderResumoPainel`): concluídas no dia com anel de progresso, agenda do dia, fila em aberto e concluídas por pessoa (fora do perfil Pessoal). O texto, o botão Copiar, a Imagem e o PDF continuam como eram.
- **Indicadores**: blocos em grade (fila, criadas × concluídas ao lado da distribuição, prazos, por pessoa, uso do assessor).
- **Cronograma**: barras de progresso na lista de projetos, no topo do projeto e em cada etapa; no portal `/cronograma`, cabeçalho com progresso geral.
- Cores com significado continuam fixas (urgente, atrasado, etiquetas); as dos tipos de agenda foram conferidas (contraste acima de 4,5 no claro e no escuro).

- **Layout v4 (mesmo dia)**: o que faltava. **E-mails**: contas como pílulas, cartão com iniciais do remetente, etiquetas abaixo e sugestão de compromisso em destaque. **Buscar**: campo grande com lupa e sugestões "Experimente" feitas com o que já existe (nomes de clientes/projetos, ou as primeiras palavras das atividades no perfil Pessoal; `usarSugestaoBusca`). **Clientes/Projetos**: cartão com inicial. **Pendências**: cabeçalho com inicial e contagem. **Treinamentos**: barra de progresso por cliente/projeto. **Ajuda e Configurações**: cartões arredondados. A **Lâmina** continua com cores fixas de propósito (imagem/PDF iguais em qualquer tema).
- **Agenda, visão Calendário (2026-10-12)**: passou a mostrar o **mês completo** em semanas (domingo a sábado), com o que está agendado em cada dia, o dia de hoje destacado, feriados e dias de outros meses esmaecidos. Clicar num compromisso abre a edição; clicar num dia vazio abre um novo agendamento já com aquela data (`novoAgendamentoNoDia`). O título do mês passou a ficar em "Outubro de 2026".
- **Atividades, fiel ao protótipo (2026-10-12)**: cabeçalho com título, subtítulo e os botões "Gerar relatório" e "+ Nova atividade" à direita; filtros de pessoa em pílulas com inicial (também na Agenda e nos Indicadores) e a legenda das etiquetas ao lado; colunas que dividem a largura da tela (rolagem horizontal só quando há mais de quatro); o cartão tem a **faixa colorida da etiqueta no topo** (`data-label`), título em destaque, cliente e idade ("hoje", "3 dias") numa linha e a pessoa com "pedido por" na outra; o ✕ de excluir aparece ao passar o mouse (em telas sem mouse fica sempre visível). Os limites de cor da idade seguem os de antes (8 e 15 dias).

### 9.9 Bom dia: tempo e manchetes (2026-10-12)
Bloco no topo do Resumo do Dia, só no perfil Pessoal. **Sem IA e sem chave**, então não gasta token. Tempo: Open-Meteo (geocodificação + previsão de 3 dias), chamado direto do navegador. Manchetes: Edge Function `bom-dia-noticias` (`verify_jwt = true`, publicada), que lê o RSS aberto do Google Notícias (mundo, Brasil, estado e cidade) e devolve só título, fonte e link; a matéria abre no site de origem. O local (país, estado, cidade) fica em `localStorage` (`ws_bomdia_local`, padrão São Paulo, SP) e se define em Configurações → "📍 Localização (tempo e notícias)": em filtros encadeados (país → estados → cidades; Brasil pelo IBGE, outros países pelo CountriesNow, ambos grátis; se a lista não vier, vira campo de texto) ou pelo botão "Usar minha localização" (o navegador pede permissão; a cidade vem das coordenadas pelo BigDataCloud, grátis e sem chave). O botão "Detectar onde estou" aparece no bloco enquanto nada foi escolhido. Cache de 30 min em memória. Atenção para o lançamento comercial: o Open-Meteo gratuito é só para uso não comercial (há plano pago) e os termos de cada fonte de notícias devem ser conferidos.

- **Portal do cliente com linha do tempo (2026-10-12):** `/cronograma` ganhou, abaixo do cabeçalho, a linha do tempo das etapas (círculos numerados com ✓ nas concluídas, vermelho nas bloqueadas, clicáveis: rolam até a etapa), o aviso "N itens dependem de você" (itens do cliente ainda pendentes) e o contador "x/y concluídos" em cada etapa. Só leitura e estilo; a escrita do cliente continua só pela função `atualizar_item_cronograma_cliente`.

### 9.10 Datas comemorativas sempre visíveis e raias editáveis (2026-10-12)
- **Calendário e Agenda:** as datas comemorativas padrão (Dia das Crianças, Halloween, Black Friday etc.) aparecem sozinhas, sem precisar do botão "Sincronizar" em cada workspace (as que mudam a cada ano são calculadas). Os feriados nacionais continuam vindos da BrasilAPI e, se ela falhar, são calculados no navegador (Páscoa, Carnaval, Corpus Christi etc.). Quem cadastrou datas no workspace continua com elas (sem duplicar). Configurações → Feriados & Datas tem a caixa "Mostrar as datas comemorativas padrão" (preferência do navegador). Nas visões Lista e Cards, um aviso "🎉 Hoje: ..." aparece no topo.
- **Raias do quadro de Atividades:** quem administra o workspace (o dono no Pessoal, o admin em Equipe e Gestão de Projeto) cria ("+ Nova raia" no fim do quadro), renomeia (✎) e remove (✕) raias direto no quadro, e também em Configurações. Só se remove raia vazia (sem nenhuma atividade); com atividades, o aviso manda mover ou desativar. A raia "Concluído" não pode ser removida (é usada nos relatórios).

### 9.11 Títulos grandes nas telas (2026-10-12)
Todas as telas principais abrem com o título grande, no mesmo estilo de Atividades: Agenda, E-mails, Resumo do Dia, Indicadores, Buscar e Cronograma (classe `view-titulo`), e Pendências, Treinamentos e Lâmina ganharam cabeçalho (`view-head`) com título e uma frase de apoio. Só estilo e marcação.

- **Nova pendência direto da aba Pendências (2026-10-12):** botão "+ Nova pendência" no cabeçalho da tela: escolhe o cliente/projeto/setor, de quem é (deles ou nossa), escreve o texto e, se quiser, uma observação. Também continua possível criar dentro da ficha de cada cliente.

- **Ajuste (2026-10-12):** a raia "Concluído" não mostra mais os botões de renomear/remover no cabeçalho (ela é fixa); as demais raias mostram ✎ e ✕ para quem administra o workspace.


### Datas comemorativas: auditoria e botão no calendário (2026-10-19)
A lista embutida `DEFAULT_FERIADOS_COMERCIAIS` passou de 102 para **117 datas** (tecnologia e profissões: Dia do Profissional de TI 19/10, da Informática, do Backup, da Segurança da Informação, da Internet, da Proteção de Dados, do Publicitário, do Profissional de RH, entre outras). A conferência das datas está em `docs/datas-comemorativas-auditoria.md` (nada foi removido; divergências ficam para decisão). No Calendário da Agenda, o botão **🎉 + Data comemorativa** e o link que aparece ao passar o mouse num dia abrem uma janela para cadastrar uma data do espaço (nome, dia, mês e tipo); ela repete todo ano e fica em Configurações → Feriados & Datas.

### Meus dados e logo (recibos), perfil Pessoal (2026-10-21)
Configurações → "🧾 Meus dados e logo (recibos)" (só perfil Pessoal; só o administrador edita). A pessoa escolhe **Pessoa física (CPF)** ou **Pessoa jurídica (CNPJ)** (razão social e nome fantasia), informa CPF/CNPJ (máscara e conferência dos dígitos), telefone, e-mail e endereço (CEP com busca automática pelo ViaCEP), **informa as **redes sociais** (uma linha por rede: escolhe Instagram, Facebook, WhatsApp, TikTok, YouTube, X, LinkedIn, Site ou Outra e digita o usuário/endereço; saem no cabeçalho do recibo com o ícone da rede; guardado como JSON em `emissor_dados.redes_sociais`), importa a logo** (PNG, JPG, WEBP ou SVG, até 5 MB; reduzida a 800 px) e a **assinatura** (desenhada com o dedo ou o mouse, ou importada como imagem). Tabela `emissor_dados` (uma linha por espaço; leitura para membros, escrita só do admin) e bucket **privado** `emissor-imagens` (URL assinada de 1 h; pasta = id do espaço). É a base dos recibos; a emissão está na aba **Recibos** (abaixo).

### Aba Recibos, perfil Pessoal (2026-10-21)
Grátis, opcional: Configurações → interruptor da aba Recibos (`workspaces.usa_recibos`, só admin). A aba lista os recibos (busca por nº, cliente ou código) e **+ Novo recibo**: cliente (da lista de Clientes ou digitado), CPF/CNPJ opcional, data, referente a, valor (mostra o **valor por extenso**) e condição de pagamento (Pix, dinheiro, débito, crédito à vista, **crédito parcelado em 2 a 24×** com tabela de parcelas e vencimentos, transferência). Se o cliente for pessoa física (CPF digitado), aparece a opção **"Mostrar o CPF no recibo"** (marcada por padrão); desmarcada, o CPF não entra no recibo nem é guardado. Caixa "O cliente vai assinar na tela agora": abre uma área para o cliente desenhar a assinatura (também dá para coletar depois, pelo recibo aberto). O recibo (A4, com logo, dados e assinatura da loja de "Meus dados") pode ser **impresso / salvo em PDF**, **baixado como imagem** ou **enviado por WhatsApp** (texto com o código, pelo modal do WhatsApp, para quem tem o recurso). Cor do recibo em `emissor_dados.cor_recibo`. Aviso no recibo: não substitui nota fiscal.

**Documento do cliente:** o cadastro do cliente ganhou o campo **Documento** (seletor CPF/CNPJ + número, com máscara e conferência dos dígitos; opcional; colunas `entidades.documento_tipo` e `documento`). No novo recibo, ao escolher um cliente cadastrado o CPF/CNPJ vem preenchido. **Enviar por WhatsApp com arquivo:** no recibo aberto, **📲 Enviar por WhatsApp** abre a mensagem com a opção de anexar o recibo como **imagem (PNG)** ou **PDF** (ou só o texto). O arquivo é gerado no navegador (html2canvas; o PDF é montado sem biblioteca), guardado no bucket privado `whatsapp-anexos/<id de quem envia>/` só até a mensagem sair e depois apagado. A imagem vai com o texto como legenda; o PDF vai como documento e o texto em seguida. Há também **📄 Baixar PDF**. No modal da mensagem, "Preencher a partir de" agora é um campo de busca de compromissos e atividades. Funções `whatsapp-api` e `whatsapp-agendadas` na v8. **Editar:** o botão ✏️ Editar (recibos emitidos) abre o formulário já preenchido; como o recibo emitido não muda, ao salvar o sistema **cancela o antigo e emite um novo** (novo número), depois de pedir confirmação. **Integridade:** tabela `recibos`; triggers impedem alterar qualquer dado do recibo emitido (corrige-se cancelando e emitindo outro; cancelado não reativa e o número não é reaproveitado). Número sequencial por espaço (com trava), código de 8 caracteres, **hash SHA-256** calculado no navegador logo após emitir e gravado uma única vez, dados do emissor congelados no recibo (`emissor`). Assinatura do cliente em `emissor-imagens/<espaço>/recibo-<id>.png` com data/hora. É assinatura eletrônica simples; confirmar validade com contador/advogado. **Link de assinatura e conferência pública (2026-10-31):** no recibo aberto, **🔗 Pedir assinatura por link** gera um endereço `/recibo?t=<token>` (token aleatório, **uso único, vale 7 dias**; repetir o pedido devolve o mesmo link enquanto valer) e abre a mensagem do WhatsApp com o texto pronto (ou copia o link, se o WhatsApp não estiver conectado). O cliente abre no celular, vê valor, emissor e forma de pagamento, **assina com o dedo** e o recibo passa a mostrar "Assinou em … pelo link · IP …". Fica registrado: data/hora, **IP** e aparelho (`recibos.assinado_ip`, `assinado_agente`, `assinado_via`); a imagem fica em `recibos.assinatura_cliente_img` (caminho `inline:<id>`). Depois de assinado, um trigger impede trocar a assinatura. **Conferência pública:** o recibo ganhou um **QR code** (e o endereço escrito) para `/recibo?c=<código>`; a página recalcula o SHA-256 no banco (`recibo_verificar`) e diz se o recibo é autêntico, está cancelado ou não confere, mostrando só o essencial (emissor, nome abreviado do cliente, valor, forma, assinatura sim/não; CPF do emissor mascarado). Tudo por funções SQL (`recibo_gerar_link`, `recibo_link_dados`, `recibo_link_assinar`, `recibo_verificar`) e a página `deploy/public/recibo.html`, **sem Edge Function**. O QR usa a biblioteca `qrcode-generator` (cdnjs); se não carregar, o recibo sai sem o QR e com o endereço escrito.

### Meu uso do Claude, perfil Pessoal (2027-01-01)
Bloco em Indicadores, abaixo de "Uso do Assessor Pessoal": mensalidade, quanto resta do limite da semana, créditos, saldo da API e a divisão da mensalidade entre Intelipulse e Pessoal pelos tokens das conversas medidas. Os cartões Intelipulse e Pessoal mostram a porcentagem estimada da semana e o valor em reais (a semana custa mensalidade × 12 ÷ 52): o Pessoal vem dos tokens medidos e a Intelipulse é a sobra do total lido pelo robô. Cada semana fica guardada em `claude_semanas`. O cartão "Ainda resta no mês" soma a sobra da semana e as semanas até a renovação, em reais e em tokens (estimativa). Sem a calibração (`claude_saldo.tokens_por_pct`), os cartões voltam a mostrar só os tokens medidos. Tabelas `claude_saldo` e `claude_uso` (RLS: só o dono lê; o navegador não grava). O limite é lido por um robô do GitHub Actions, quatro vezes por dia, e chega pela Edge Function `claude-uso-receber`, que confere a identidade do repositório. Detalhes no `CLAUDE.md`.
