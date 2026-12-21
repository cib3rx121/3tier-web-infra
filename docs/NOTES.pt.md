# Registo de Aprendizagem

[English](NOTES.md) | **Português**

Notas sobre cada etapa do projeto: o que fiz, o que aprendi e os problemas que encontrei.

## Etapa 1a: Instalar o Docker Engine no WSL2

Ambiente: Windows com WSL2, Ubuntu 26.04 LTS, com systemd ativo.

Instalei o Docker Engine a partir do repositório apt oficial do Docker e uso-o apenas pela linha de
comandos, sem o Docker Desktop. É mais parecido com a forma como o Docker corre num servidor Linux real.

### O que fiz

1. Acrescentei a chave GPG e o repositório apt do Docker e instalei `docker-ce`, `docker-ce-cli`,
   `containerd.io`, `docker-buildx-plugin` e `docker-compose-plugin`.
2. Ativei o serviço no arranque com `systemctl enable docker`.
3. Acrescentei o meu utilizador ao grupo `docker` para poder correr `docker` sem `sudo`.
4. Verifiquei a instalação com `docker version`, `docker compose version` e `docker run hello-world`.

### O que aprendi

O Docker é um sistema cliente-servidor. O comando `docker` é apenas um cliente que envia pedidos ao
daemon (`dockerd`) através de um socket Unix em `/run/docker.sock`. O `docker version` mostra os dois
lados: se só aparecer a secção Client, o daemon não está a correr ou eu não tenho acesso ao socket.

O daemon delega o trabalho propriamente dito noutros componentes:

```
docker (CLI) -> dockerd -> containerd -> runc -> contentor
```

O `runc` é a peça que cria o contentor, que não passa de um processo Linux normal, isolado com
namespaces e limitado com cgroups. Ao contrário de uma máquina virtual, um contentor partilha o kernel
do host.

Pertencer ao grupo `docker` equivale, na prática, a ter acesso de root. O daemon corre como root, por isso
quem consegue falar com o socket dele pode, por exemplo, arrancar um contentor que monta todo o sistema
de ficheiros do host. O acesso a este grupo deve ser tratado com o mesmo cuidado que o `sudo`.

Uma imagem é um modelo só de leitura. Um contentor é uma instância em execução criada a partir de uma
imagem.

### Resolução de problemas: timeout ao descarregar o hello-world

O primeiro `docker run hello-world` falhou com:

```
Error response from daemon: ... Get "https://registry-1.docker.io/v2/library/hello-world/manifests/sha256:...":
net/http: timeout awaiting response headers
```

Dois detalhes da mensagem ajudaram a delimitar o problema. Primeiro, o erro veio do daemon, que é o
componente que descarrega as imagens. Se fosse preciso um proxy, teria de ser configurado no serviço
systemd do daemon e não apenas na minha shell. Segundo, o URL já incluía o digest da imagem, o que
significa que a resolução DNS e o primeiro pedido ao Docker Hub tinham funcionado. A rede estava
acessível, mas instável.

Repetir o comando funcionou, por isso foi um problema de rede temporário. Se continuasse a falhar, as
minhas próximas verificações seriam:

- `curl -sI https://registry-1.docker.io/v2/` para testar a ligação fora do Docker (espera-se uma resposta `401`)
- `env | grep -i proxy` para procurar configurações de proxy
- `journalctl -u docker` para ler os logs do daemon
- problemas de VPN ou de MTU, que são comuns no WSL2

## Configurar o Git e o GitHub

Antes de escrever qualquer código de infraestrutura, configurei o controlo de versões, para que o
histórico do projeto mostre como foi evoluindo.

### O que fiz

1. Inicializei o repositório e mudei o nome da branch por defeito de `master` para `main` com
   `git branch -m main`. Também defini `init.defaultBranch main` globalmente, para que os novos
   repositórios comecem em `main`.
2. Configurei a minha identidade globalmente (`user.name` e `user.email`).
3. Ativei "Keep my email addresses private" e "Block command line pushes that expose my email" no
   GitHub e usei o meu endereço noreply do GitHub como `user.email`.
4. Gerei um par de chaves SSH Ed25519, acrescentei a chave pública ao GitHub e testei com
   `ssh -T git@github.com`.
5. Criei um repositório vazio no GitHub, acrescentei-o como remote `origin` e fiz push com
   `git push -u origin main`.

### O que aprendi

O `user.name` e o `user.email` são apenas etiquetas guardadas em cada commit. O Git não os verifica e não
têm nada a ver com autenticação. O GitHub associa um commit a uma conta pelo endereço de email, e é por
isso que tem de ser um endereço verificado ou o noreply. Provar quem fez realmente um commit exige
commits assinados (GPG ou SSH).

O Git não valida as chaves de configuração. Escrevi `user.mail` em vez de `user.email` e o Git guardou-a
sem se queixar. O `git config list --show-scope` foi útil para ver exatamente o que estava definido e
onde: as definições `global` ficam em `~/.gitconfig` e as `local` no `.git/config` do repositório.

Com autenticação por chave SSH, o GitHub só guarda a chave pública. Quando me ligo, o servidor envia um
desafio que só pode ser respondido com a chave privada, por isso a chave privada nunca sai da minha
máquina. O SSH reforça isto recusando-se a usar uma chave privada que outros utilizadores consigam ler, e
é por isso que o `ssh-keygen` a cria com permissões `600` dentro de uma pasta `700`, enquanto o ficheiro
`.pub` fica com `644`.

Na primeira ligação, o SSH pediu-me para confirmar a fingerprint da chave do servidor do GitHub. Depois
de aceite, fica guardada em `~/.ssh/known_hosts`, e o SSH avisa-me se alguma vez mudar, o que protege
contra ataques man-in-the-middle.

O `git commit --amend` não edita um commit: substitui-o por um novo, e é por isso que o hash mudou. É
seguro antes do push, mas depois do push reescreve histórico partilhado e obriga a um force push.

### Resolução de problemas: o push pediu um username

O `git push` pediu um username, o que nunca deve acontecer com autenticação SSH. O `git remote -v` mostrou
que eu tinha copiado o URL HTTPS (`https://github.com/...`) em vez do SSH (`git@github.com:...`).
Corrigi com:

```
git remote set-url origin git@github.com:cib3rx121/3tier-web-infra.git
```

## Etapa 1b: Correr o Nginx manualmente com docker run

Antes de usar o Docker Compose, quis perceber o que ele faz por mim, por isso corri primeiro o Nginx à mão.

### O que fiz

1. Arranquei o Nginx em segundo plano, publicando o porto 8080 do host para o porto 80 do contentor:

   ```
   docker run -d --name web -p 8080:80 nginx:1.27-alpine
   ```

2. Inspecionei-o com `docker ps`, `docker logs web` e `docker exec -it web sh`.
3. Recriei o contentor com um bind mount, para o Nginx servir uma página a partir de uma pasta da minha
   máquina:

   ```
   docker run -d --name web -p 8080:80 -v ~/Projetos/nginx_teste:/usr/share/nginx/html:ro nginx:1.27-alpine
   ```

### O que aprendi

**Tags fixas.** Usei `nginx:1.27-alpine` em vez de `latest`. A `latest` muda sempre que sai uma versão
nova, por isso o mesmo comando podia dar-me um Nginx diferente daqui a uns meses. O Alpine é uma
distribuição mínima (musl e busybox, `sh` em vez de `bash`), o que mantém a imagem pequena e reduz a
superfície de ataque.

**Portos publicados.** O `-p 8080:80` liga o porto 8080 do host ao porto 80 dentro do contentor. O
`docker ps` mostrou `0.0.0.0:8080->80/tcp`, o que significa que o porto está aberto em todas as
interfaces de rede e não só para a minha máquina. Em desenvolvimento local, `-p 127.0.0.1:8080:80`
limitá-lo-ia ao localhost.

**Logs.** A imagem oficial envia os logs de acesso e de erro do Nginx para o stdout e o stderr, que é o
que o `docker logs` lê. A aplicação não gere ficheiros de log: é a plataforma que recolhe o output. O IP
do cliente no log de acesso era `172.17.0.1`, o gateway da rede bridge por defeito do Docker, e não o meu
endereço real, porque o Docker faz NAT ao tráfego. Isto vai ser importante quando o Nginx estiver à frente
do Tomcat. O 404 para `/favicon.ico` era só o browser a pedir o ícone do separador. A mensagem de erro
terminava com `(2: No such file or directory)`, que é o errno `ENOENT` da chamada `open()` em C.

**Processos dentro do contentor.** O `ps` mostrou apenas alguns processos, porque o contentor tem o seu
próprio PID namespace:

- O processo master do Nginx corre como root e é o PID 1. Precisa de root para abrir o porto 80.
- Os processos worker, que tratam os pedidos, correm como o utilizador sem privilégios `nginx`. Eram 12,
  um por thread do CPU (`worker_processes auto`).
- O Nginx corre com `daemon off;`. Um contentor vive enquanto o seu PID 1 viver, por isso, se o Nginx
  passasse para segundo plano como faria num servidor normal, o contentor parava logo.

**Os contentores são descartáveis.** Os portos e os mounts ficam definidos quando o contentor é criado.
Para acrescentar um bind mount, tive de parar, remover e recriar o contentor; o `docker update` só altera
limites de recursos e a política de restart. Isto é intencional: a configuração vive no comando (mais
tarde, no ficheiro do Compose) e os dados vivem fora do contentor, por isso recriá-lo não custa nada. As
alterações feitas à mão dentro de um contentor perdem-se quando ele é removido.

**Imagem vs. contentor.** Uma imagem é um modelo só de leitura, feito de camadas partilhadas entre imagens.
Um contentor acrescenta por cima uma camada fina de escrita (copy-on-write). Remover o contentor apaga essa
camada mas mantém a imagem, por isso o `docker run` seguinte arranca logo a partir da cópia local. Um nome
de imagem como `nginx:1.27-alpine` é a forma abreviada de `docker.io/library/nginx:1.27-alpine`.

**Bind mounts.** Um bind mount não é uma cópia nem um symlink: o kernel faz a mesma pasta do host aparecer
noutro caminho, dentro do mount namespace do contentor. Editar o `index.html` no host teve efeito
imediato, sem reiniciar nada. O mount também tapa o que a imagem tinha nesse caminho, e é por isso que o
`50x.html` da imagem desapareceu de `/usr/share/nginx/html`.

**Mounts só de leitura.** Com `:ro`, o `touch` dentro do contentor falhou com `Read-only file system`,
mesmo como root. A restrição é imposta pelo kernel ao nível do mount. O Nginx só precisa de ler as
páginas, por isso dar-lhe acesso de escrita a uma pasta do host violaria o princípio do menor privilégio.

### Resolução de problemas

**Erro no nome da imagem.** Escrevi primeiro `ngix` e recebi `pull access denied ... repository does not
exist or may require 'docker login'`. O registry dá a mesma resposta quer o repositório não exista quer
seja privado, para não revelar que repositórios privados existem. O erro também lembra o typosquatting:
há atacantes que publicam imagens com nomes parecidos com os de imagens populares, por isso vale a pena
confirmar que uma imagem é oficial.

**Erro no caminho do bind mount.** Escrevi `nginx_test` em vez de `nginx_teste`. O Docker não deu erro:
criou uma pasta `nginx_test` nova e vazia, pertencente ao root (o daemon corre como root), e montou-a,
por isso o Nginx não tinha nada para servir. O `--mount type=bind,source=...,target=...` é mais rigoroso
e falha se o caminho de origem não existir. Consegui apagar a pasta vazia do root sem `sudo`, porque
remover uma entrada de uma pasta só exige permissão de escrita na pasta-mãe, que é minha.

**O browser continuava a mostrar a página por defeito.** O `curl http://localhost:8080` devolvia a minha
página, e o `docker logs` não mostrava nenhum pedido novo quando eu fazia refresh, por isso o Firefox
estava a responder a partir da cache. A página por defeito tinha uma data `Last-Modified` antiga e nenhum
cabeçalho `Cache-Control`, por isso o browser aplicou heuristic caching e guardou-a. Um refresh forçado
(Ctrl+Shift+R) resolveu. Lição: testar primeiro com o `curl`, que não tem cache.

## Etapa 2: Correr o PostgreSQL num contentor

O objetivo desta etapa foi correr a camada de dados sozinha e perceber onde ficam os seus dados.

### O que fiz

1. Arranquei o PostgreSQL sem publicar nenhum porto:

   ```
   docker run -d --name db -e POSTGRES_DB=dbapp -e POSTGRES_PASSWORD=... postgres:17-alpine
   ```

2. Liguei-me com o cliente `psql` que vem na imagem, criei uma tabela e inseri algumas linhas:

   ```
   docker exec -it db psql -U postgres -d dbapp
   ```

3. Removi o contentor, criei um novo com o mesmo comando e descobri que a tabela tinha desaparecido.
4. Recriei o contentor com um volume com nome, inseri dados outra vez, removi e recriei o contentor e
   confirmei que os dados continuavam lá:

   ```
   docker run -d --name db -v pgdata:/var/lib/postgresql/data -e POSTGRES_DB=dbapp -e POSTGRES_PASSWORD=... postgres:17-alpine
   ```

5. Limpei os volumes anónimos órfãos com `docker volume prune`.

### O que aprendi

**Fixar a versão maior numa imagem de base de dados.** Uma tag como `alpine3.25` fixa o sistema operativo,
mas não o PostgreSQL, por isso passaria sozinha para a versão maior seguinte. O formato em disco do
PostgreSQL não é compatível entre versões maiores, por isso o servidor novo recusar-se-ia a arrancar com
os dados antigos, e a atualização exige uma migração (`pg_dump`/restore ou `pg_upgrade`). A `17-alpine`
mantém-se na 17 e continua a receber as correções compatíveis 17.x.

**Configuração através de variáveis de ambiente.** A imagem oficial exige a `POSTGRES_PASSWORD` e
recusa-se a arrancar sem ela. A `POSTGRES_USER` e a `POSTGRES_DB` são opcionais. Todas só são usadas
quando a pasta de dados está vazia: nos arranques seguintes, o log diz `Database directory appears to
contain a database; Skipping initialization`, por isso mudar a variável da password não muda a password
de uma base de dados existente. As passwords passadas com `-e` também ficam visíveis no `docker inspect` e
no histórico da shell, o que resolvi na etapa do Compose.

**Sem porto publicado.** O PostgreSQL continua a escutar no 5432 dentro do contentor (o `docker ps` mostra
`5432/tcp` sem mapeamento para o host). O `-p` só reencaminha um porto do host para o contentor. Nada fora
do Docker precisa de chegar à base de dados: o Tomcat vai ligar-se a partir de outro contentor na mesma
rede Docker, e eu posso usar o `docker exec` para correr o `psql` dentro do contentor. Não publicar o porto
mantém-no fora da minha rede.

**O primeiro arranque acontece duas vezes.** O entrypoint corre o `initdb` para criar a pasta de dados em
`/var/lib/postgresql/data`, arranca um servidor temporário que só escuta no socket Unix para criar a base
de dados e correr os scripts que existirem em `/docker-entrypoint-initdb.d/`, desliga-o e depois arranca o
servidor definitivo como PID 1. A linha `database system is ready to accept connections` aparece duas
vezes, e só a segunda significa que a base de dados aceita ligações de rede. Os healthchecks devem usar o
`pg_isready` em vez de procurar texto nos logs.

**As ligações locais usam autenticação trust.** O `initdb` avisa que as ligações locais (pelo socket Unix
dentro do contentor) são de confiança, e é por isso que o `psql` não pediu password. As ligações TCP, que
a aplicação vai usar, exigem password.

**Volumes anónimos.** Depois de recriar o contentor, o `docker volume ls` mostrou três volumes que eu nunca
tinha criado. O `docker image inspect postgres:17-alpine` mostrou porquê: a imagem declara
`"Volumes": {"/var/lib/postgresql/data": {}}`, por isso o Docker cria um volume anónimo para cada contentor
novo. O `docker rm` não apaga volumes anónimos, por isso a minha tabela não tinha sido destruída: estava
num volume órfão com um nome aleatório, de que o contentor novo não sabia nada. Isso desperdiça espaço em
disco (o `docker volume prune` recuperou 97 MB de três bases de dados quase vazias) e torna os dados
difíceis de encontrar.

**Volumes com nome.** Com `-v pgdata:/var/lib/postgresql/data`, os dados vivem num volume que existe
independentemente de qualquer contentor, por isso um contentor novo monta os mesmos dados. A sintaxe é a
mesma do bind mount: um caminho (`/...` ou `~/...`) significa um bind mount para uma pasta escolhida por
mim, e um nome simples significa um volume gerido pelo Docker em `/var/lib/docker/volumes`. As imagens
contêm software e configuração que não mudam durante a execução; os volumes contêm dados que mudam e têm
de sobreviver ao contentor. O schema da base de dados pode ser criado por scripts de inicialização, mas os
dados em si pertencem a um volume. O `docker volume prune` só remove volumes anónimos, por isso o `pgdata`
estava seguro.

**Encerramento limpo e o WAL.** O `docker stop` envia `SIGTERM`, o PostgreSQL desliga-se de forma limpa e
o arranque seguinte regista `database system was shut down at ...`. Depois de uma paragem brusca
(`SIGKILL`, falta de energia), registaria `database system was interrupted` e repetiria o Write-Ahead Log,
onde cada alteração é registada antes de ser aplicada aos ficheiros de dados. É assim que uma transação
confirmada sobrevive a uma falha. As entradas periódicas `checkpoint starting: time` (de 5 em 5 minutos,
por defeito) escrevem em disco as páginas alteradas, para que o WAL mais antigo deixe de ser necessário
para a recuperação.

### Resolução de problemas

**O contentor terminou logo.** A minha primeira tentativa usou `-e POSTGRES_DB:dbapp -e POSTGRES_PASSWORD:dbpass`,
com `:` em vez de `=`. Sem `=`, `-e NOME` significa "copia esta variável da minha shell", e não existia
nenhuma variável com esse nome, por isso nada foi passado. O contentor parou com `Exited (1)` e o
`docker logs db` mostrou `superuser password is not specified`. Um contentor que falha não é removido
automaticamente, por isso o nome `db` continuou ocupado até eu correr `docker rm db`.

**O `psql` parecia preso.** O prompt mudou de `dbapp=#` para `dbapp-#` quando me esqueci do `;`. Os
comandos SQL terminam com ponto e vírgula; o `-` no prompt significa que o `psql` está à espera do resto
do comando.

## Etapa 3: Descrever os serviços com Docker Compose

Depois de correr cada camada à mão, passei os dois contentores para um único `docker-compose.yml`. Cada
opção do `docker run` tem um equivalente direto no ficheiro: o nome do contentor passa a nome do serviço,
o `-e` passa a `environment`, o `-v` passa a `volumes` e o `-p` passa a `ports`.

### O que fiz

1. Escrevi um `docker-compose.yml` com um serviço `db` (PostgreSQL 17 com o volume `pgdata`) e
   verifiquei-o com `docker compose config`.
2. Passei as credenciais da base de dados para um ficheiro `.env`. Criei o `.gitignore` com o `.env`
   antes de criar o próprio ficheiro, para nunca haver um momento em que o Git o pudesse apanhar, e
   confirmei com `git check-ignore -v .env`.
3. Recriei a base de dados para usar a password nova e testei a autenticação pela rede.
4. Acrescentei um serviço `web` com o Nginx, a servir a pasta `nginx/html` do repositório através de um
   bind mount só de leitura e a publicar o porto 8080.
5. Verifiquei, a partir do contentor `web`, que o serviço `db` é acessível pelo nome.

### O que aprendi

**O YAML é rigoroso com os espaços.** Uma chave e o seu valor separam-se com dois pontos seguidos de um
espaço (`image: postgres:17-alpine`); sem o espaço, a linha inteira é lida como um único texto. Uns dois
pontos dentro de um valor, como em `postgres:17-alpine` ou `pgdata:/var/lib/postgresql/data`, não têm
problema, porque não têm espaço a seguir. As listas usam `- ` em linhas separadas, e é por isso que
`volumes: pgdata:/...` numa só linha falhou com `services.db.volumes must be a array`. As variáveis de
ambiente podem ser escritas como lista (`- NOME=valor`) ou como mapa (`NOME: valor`), mas não misturando
as duas. Uma chave não pode aparecer duas vezes no mesmo nível, e a indentação deve usar dois espaços por
nível e nunca tabs. Os mapeamentos de portos ficam entre aspas porque o YAML 1.1 pode ler valores como
`22:22` como números em base 60.

**O `docker compose config` mostra o que o Compose realmente percebeu.** Também revelou o que o Compose
acrescenta por conta própria:

- um nome de projeto tirado da pasta, `3tier-web-infra`, usado como prefixo em tudo o que cria, para que
  dois projetos com um serviço `db` não entrem em conflito;
- uma rede `default` para o projeto;
- nomes completos como `3tier-web-infra_pgdata` para os volumes e `3tier-web-infra-db-1` para os
  contentores. O número no fim existe porque um serviço pode ser escalado para várias réplicas.

Como o nome do volume mudou, a base de dados do Compose começou vazia, e o contentor manual antigo e o
seu volume `pgdata` puderam ser removidos.

**Volumes com nome vs. bind mounts no Compose.** Só os volumes com nome são declarados na chave `volumes:`
de topo, porque é o Docker que os cria e gere. Um bind mount aponta para uma pasta que já existe. Um
caminho relativo tem de começar por `./`, senão o Compose trata-o como o nome de um volume, e é resolvido
a partir da pasta do ficheiro do Compose. Isso torna o repositório autossuficiente: a minha primeira
versão apontava para `~/Projetos/nginx_teste`, que só existe na minha máquina, por isso quem clonasse o
repositório ficava com uma pasta vazia, do root, no lugar dela. A base de dados usa um volume porque os
seus dados são escritos durante a execução e não pertencem ao Git; o Nginx usa um bind mount porque as
páginas são ficheiros meus, versionados no repositório e apenas lidos pelo contentor.

**Manter os segredos fora do repositório.** O Compose lê o `.env` da pasta do projeto e substitui
`${NOME}` no ficheiro. As chavetas deixam claro onde acaba o nome da variável.
`${POSTGRES_PASSWORD:?Password not set in .env}` torna a variável obrigatória: se faltar ou estiver vazia,
o Compose recusa-se a arrancar e mostra a minha mensagem, em vez de passar um valor vazio que o PostgreSQL
rejeitaria com um erro menos útil. O `docker compose config` mostra os valores substituídos, incluindo a
password; o `--quiet` só valida o ficheiro e o `--no-interpolate` mostra-o sem substituição.

**Mudar a password exige um volume novo.** A `POSTGRES_PASSWORD` só é aplicada quando a pasta de dados está
vazia, por isso, depois de mudar para uma password nova no `.env`, a base de dados existente continuava
com a antiga. Como não tinha dados, corri `docker compose down -v`. O `down` simples remove os contentores
e as redes, mas mantém os volumes; o `-v` apaga também os volumes e todos os seus dados, que é exatamente
o que não se quer numa base de dados real.

**O `pg_hba.conf` decide quem precisa de password.** Esperava que o `psql -h localhost` pedisse password,
mas não pediu. As regras do `pg_hba.conf` são avaliadas de cima para baixo e vale a primeira que
corresponder. A imagem confia no socket Unix e também nas ligações TCP a partir de `127.0.0.1` e `::1`; só
a última regra, `host all all all scram-sha-256`, exige password. Ligar ao endereço de rede do próprio
contentor (`psql -h $(hostname -i)`, que era `172.18.0.2`) correspondeu a essa última regra: uma password
errada foi rejeitada e a do `.env` foi aceite. É este o caminho que a aplicação vai usar.

**O Compose é declarativo.** Quando acrescentei o serviço `web` e voltei a correr `docker compose up -d`, só
o contentor novo foi criado; o `db` continuou a correr sem ser tocado. O Compose compara o estado desejado
no ficheiro com o que está a correr e só altera o que for diferente.

**Descoberta de serviços através do DNS do Docker.** A partir do contentor `web`, o `ping db` e o
`nslookup db` resolveram a base de dados para `172.18.0.2`. A resposta veio de `127.0.0.11`, um servidor
DNS que o Docker disponibiliza dentro de cada contentor em redes criadas pelo utilizador. Responde pelos
nomes dos serviços e reencaminha tudo o resto para o resolver do host. É um endereço de loopback e não
privado: `127.0.0.0/8` nunca sai da máquina (aqui, do contentor), enquanto `10.0.0.0/8`, `172.16.0.0/12` e
`192.168.0.0/16` são as gamas privadas usadas pelas redes locais, incluindo as do próprio Docker
(`172.18.0.0/16` para este projeto e `172.17.0.0/16` para a bridge por defeito). A rede bridge por defeito
do Docker não oferece esta resolução de nomes, o que é uma das razões para deixar o Compose criar uma rede
por projeto.

## Etapa 4: Empacotar a aplicação Java e corrê-la no Tomcat

A minha formação é em C e Assembly, não em Java, por isso o código da aplicação (`app/pom.xml` e um
servlet mínimo) foi escrito com a ajuda de um assistente de IA. A minha parte foi perceber como uma
aplicação web Java é compilada e instalada, escrever o Dockerfile e acrescentar o serviço ao Compose.

### O que fiz

1. Escrevi o `app/Dockerfile` como um build multi-stage:

   ```dockerfile
   FROM maven:3.9-eclipse-temurin-21 AS build
   WORKDIR /build
   COPY pom.xml .
   COPY src ./src
   RUN mvn package
   FROM tomcat:11.0-jre21-temurin
   COPY --from=build /build/target/app.war /usr/local/tomcat/webapps/ROOT.war
   ```

2. Fiz o build só da primeira etapa e verifiquei o resultado com
   `docker run --rm app:build ls -la /build/target`.
3. Fiz o build da imagem completa e testei-a sozinha com `docker run --rm -p 8081:8080 app:dev`, usando o
   8081 no host porque o Nginx já ocupa o 8080.
4. Acrescentei um serviço `app` ao Compose com `build: ./app` e sem portos publicados, e testei-o a partir
   do contentor do Nginx com `docker compose exec web wget -qO- http://app:8080/hello`.

### O que aprendi

**Como uma aplicação web Java se compara com o que conheço de C.** O `javac` compila os ficheiros `.java`
em ficheiros `.class`, que são bytecode para a JVM e não código máquina, por isso o mesmo ficheiro corre
em qualquer plataforma com uma JVM. Um `.jar` agrupa classes como uma biblioteca, e um `.war` (web
archive) é um ZIP com toda a aplicação web, numa estrutura que o Tomcat conhece (`WEB-INF/classes/...`).
O Maven faz o papel do `make` e de um gestor de pacotes: o `pom.xml` descreve o build e o Maven descarrega
as dependências. Um servlet não tem `main()`. O Tomcat é um servidor HTTP escrito em Java que carrega as
classes do `.war`, de forma parecida com um programa em C que carrega um plugin com `dlopen()`, e chama o
`doGet()` do servlet como um callback para cada pedido.

**Dependências `provided`.** A API dos servlets é precisa para compilar, mas o Tomcat já a traz, por isso o
Maven deixa-a fora do `.war`, da mesma forma que se compila contra os headers da libc sem distribuir a
libc. É por isso que o `app.war` inteiro tem menos de 3 KB.

**Os builds multi-stage deixam as ferramentas de compilação fora da imagem final.** A primeira etapa tem o
JDK completo (compilador e ferramentas), o Maven, as dependências que o Maven descarregou para `~/.m2`, o
código-fonte e o resultado intermédio do build. Cada `FROM` começa uma imagem nova do zero, e só passa
para a seguinte o que for copiado explicitamente com `COPY --from=build`, aqui apenas o `.war`. A imagem
final só tem o JRE (o runtime, sem o compilador), o Tomcat e a aplicação, por isso é muito mais pequena e
tem menos software que possa ter vulnerabilidades. É a mesma ideia de compilar um programa em C numa
máquina de build e distribuir só o binário. O `--from=build` refere-se à etapa com o nome dado em
`AS build`, e não a uma tag de imagem; só a última etapa recebe a tag passada com `-t`, e as etapas
anteriores ficam na cache de build.

**Cache de build e ordem das camadas.** O segundo build demorou 1 segundo em vez de 105, com todos os
passos marcados como `CACHED`. Cada instrução gera uma camada, e o Docker reutiliza-a quando a instrução
e os seus dados de entrada (no `COPY`, o checksum dos ficheiros) não mudaram. Quando um passo muda, todos
os seguintes são refeitos. Com o meu Dockerfile atual, alterar uma única linha de Java invalida o
`COPY src`, por isso o `mvn package` volta a correr e descarrega outra vez todas as dependências. Copiar
primeiro o `pom.xml` e correr `mvn dependency:go-offline` antes de copiar o `src` manteria as dependências
em cache até o `pom.xml` mudar. A regra geral é pôr o que muda pouco antes do que muda muito. O Compose
usa a mesma cache do BuildKit, por isso o `docker compose up --build` também ficou todo em cache.

**As imagens têm um comando por defeito.** Correr `docker run app:build` sem comando arrancou o `mvn` sem
argumentos, que falhou com `No goals have been specified`, porque a imagem herda o `CMD` da imagem base do
Maven. Tudo o que vier depois do nome da imagem substitui esse comando. A imagem final herda o
`catalina.sh run` da imagem do Tomcat, por isso não precisa de um `CMD` próprio. O `--rm` remove o
contentor assim que ele termina, o que é prático para comandos pontuais.

**Context paths.** O Tomcat usa o nome do ficheiro em `webapps/` como caminho no URL: o `app.war` é servido
em `/app/` e o `ROOT.war` em `/`. Testei os dois: com o `ROOT.war`, o `/hello` devolveu 200 e o
`/app/hello` devolveu 404. A localização da pasta `webapps/` vem da `CATALINA_HOME` da imagem, que é
`/usr/local/tomcat`.

**Ler o log de arranque do Tomcat.** O log mostra o arranque do connector HTTP (`http-nio-8080`), a
instalação do `ROOT.war` e o tempo total de arranque, que foi inferior a um segundo.

**A página de 404 revela a versão do servidor.** A página de erro por defeito do Tomcat termina com
`Apache Tomcat/11.0.30`, o que diz a um atacante exatamente que vulnerabilidades procurar. É o mesmo
problema que o `server_tokens off` resolve no Nginx, e vou tratar dele na etapa de hardening.

**A camada da aplicação fica privada.** No Compose, o serviço `app` não tem a entrada `ports:`, por isso o
`docker compose ps` mostra `8080/tcp` sem mapeamento para o host e o serviço não é acessível a partir da
minha máquina. O Nginx chega-lhe como `app:8080` através do DNS do Docker, que é como vai reencaminhar os
pedidos quando passar a ser o reverse proxy.

### Resolução de problemas

**O `docker build` exige 1 argumento.** Esqueci-me do `.` no fim, o build context. É a pasta cujos
ficheiros o `COPY` pode usar, e o erro vem do `docker buildx build` porque o `docker build` corre sobre o
BuildKit.

**O `COPY scr ./src` falhou.** Um erro de escrita no caminho de origem. Ao contrário do `-v` com uma pasta
do host inexistente, o `COPY` falha logo quando a origem não existe, que é o comportamento que eu quero.

**Nenhuma pasta `target/` na minha máquina.** Correr `ls` em `app/` não mostrava nenhum resultado do
build, porque o build aconteceu dentro da imagem. Para o ver, tive de correr o `ls` num contentor criado a
partir da imagem.

## Etapa 5: Ligar a aplicação ao PostgreSQL

O objetivo desta etapa foi pôr a aplicação a ler e escrever dados na base de dados, com todos os detalhes
da ligação tratados como configuração de infraestrutura e não no código.

Tal como na etapa 4, o código Java (`NotesServlet`, `HealthServlet` e a dependência extra no `pom.xml`)
foi escrito com a ajuda de um assistente de IA. Eu escrevi o script de inicialização da base de dados e a
configuração do driver no Dockerfile, e escrevi a configuração do pool de ligações do Tomcat com
orientação. As linhas `CATALINA_OPTS` e `COPY` dessa configuração no Dockerfile, e o bloco `environment`
do serviço `app`, foram acrescentados pelo assistente a meu pedido, depois de me explicar o que faz cada
linha.

### O que fiz

1. Criei o `db/init/01-schema.sql`, que cria a tabela `notes` e insere duas linhas, e montei a pasta
   `./db/init` só de leitura em `/docker-entrypoint-initdb.d` no serviço `db`. Depois recriei a base de
   dados com `docker compose down -v` para o script correr.
2. Acrescentei o driver JDBC do PostgreSQL à imagem do Tomcat: o `mvn dependency:copy` descarrega o
   `org.postgresql:postgresql:42.7.15` na etapa de build, e o driver é copiado para `/usr/local/tomcat/lib/`.
3. Escrevi o `app/tomcat/ROOT.xml`, que define um pool de ligações chamado `jdbc/appdb` com marcadores
   `${...}` em vez de valores reais, e copiei-o para `/usr/local/tomcat/conf/Catalina/localhost/`.
4. Ativei a substituição de variáveis de ambiente no Tomcat através do `CATALINA_OPTS` e passei
   `DB_HOST`, `DB_NAME`, `DB_USER` e `DB_PASSWORD` ao serviço `app` a partir do mesmo ficheiro `.env` que a
   base de dados usa.
5. Testei a leitura, a escrita e a recuperação de uma falha da base de dados.

### O que aprendi

**Um pool de ligações gerido pelo Tomcat.** Abrir uma ligação a uma base de dados é caro (idas e voltas
pela rede e autenticação), por isso um pool mantém algumas ligações abertas e empresta-as. A aplicação
pede o pool ao Tomcat pelo nome (`@Resource(name = "jdbc/appdb")`, uma pesquisa JNDI) e não sabe nada
sobre onde está a base de dados nem como se autenticar. Quando o código "fecha" uma ligação do pool, ela é
devolvida ao pool em vez de ser desligada. Tudo o que diz respeito à ligação (host, credenciais, tamanho
do pool, driver) vive na configuração do Tomcat, o que faz disto um assunto de infraestrutura. O
`maxTotal` limita o número de ligações abertas, o `maxIdle` o número de ligações em espera, e o
`maxWaitMillis` quanto tempo um pedido espera por uma ligação livre antes de falhar.

**Inicializar o schema automaticamente.** O entrypoint do PostgreSQL corre os ficheiros `.sql` de
`/docker-entrypoint-initdb.d` por ordem alfabética no primeiro arranque, e é por isso que o ficheiro se
chama `01-schema.sql`. Tal como as variáveis `POSTGRES_*`, os scripts só correm quando o volume de dados
está vazio: o log só passou de `ignoring /docker-entrypoint-initdb.d/*` para
`running /docker-entrypoint-initdb.d/01-schema.sql` depois do `down -v`. Quem clonar o repositório fica
agora com a tabela sem correr nada à mão. Acrescentei `NOT NULL` à coluna `text` para que seja a base de
dados, e não só a aplicação, a impor a regra.

**Onde fica o driver JDBC.** O driver JDBC é a biblioteca que fala o protocolo de rede do PostgreSQL, o
equivalente à `libpq` em C. Como o pool é criado pelo Tomcat e não pela aplicação, o driver tem de estar
na pasta `lib/` do próprio Tomcat; dentro do `.war`, o Tomcat não o veria. Fixei a versão e consultei a
informação sobre vulnerabilidades no Maven Central antes de a escolher. O passo `dependency:copy` fica
antes do `COPY src` para que o driver se mantenha em cache quando só muda o código.

**A ordem das camadas na etapa final.** A segunda etapa vai do que muda menos para o que muda mais: a
definição do `CATALINA_OPTS`, o driver, a configuração do pool e, por fim, o `.war`, que muda a cada
alteração do código.

**Manter as credenciais fora do ficheiro de configuração.** O `ROOT.xml` só contém marcadores como
`${DB_PASSWORD}`, por isso pode entrar num commit. Por defeito, o Tomcat não lê variáveis de ambiente nos
seus ficheiros XML; a opção da JVM
`-Dorg.apache.tomcat.util.digester.PROPERTY_SOURCE=org.apache.tomcat.util.digester.EnvironmentPropertySource`,
definida através do `CATALINA_OPTS` na imagem, ativa essa substituição. A password está escrita num único
sítio e percorre a stack:

```
.env -> docker-compose.yml -> DB_PASSWORD no contentor app -> ROOT.xml -> pool de ligações -> PostgreSQL
```

**Há vários "nomes" envolvidos.** `app` é o serviço do Compose e o ficheiro que o Maven gera. `ROOT` é o
nome da aplicação para o Tomcat, porque o ficheiro é instalado como `ROOT.war`, e é por isso que o seu
ficheiro de configuração tem de se chamar `ROOT.xml`. `jdbc/appdb` é o nome do pool, e tem de coincidir
entre o `Resource` no `ROOT.xml` e o `@Resource` no código.

**Ler um stack trace de Java.** Funciona como um backtrace no `gdb`: as linhas `at ...` são a pilha de
chamadas, com a chamada mais profunda em cima, e o `Caused by:` no fim é a causa original, por isso é por
aí que se começa. A única linha do meu próprio código era `NotesServlet.doGet(NotesServlet.java:46)`, a
chamada ao `getConnection()`. Seguir os erros passo a passo mostrou a configuração a ganhar forma:

| Fase                              | Causa original no log                       |
|-----------------------------------|---------------------------------------------|
| Sem driver nem configuração       | `java.sql.SQLException: No suitable driver` |
| Driver acrescentado, sem configuração | `java.lang.NullPointerException: url`   |
| Driver e configuração             | nenhuma: o `/health` devolveu `OK`          |

O primeiro erro não foi o que eu esperava. Antes de eu configurar fosse o que fosse, o Tomcat viu a
anotação `@Resource` e criou sozinho um pool vazio, sem URL e sem driver, por isso a falha veio do pool e
não de um recurso inexistente.

**Falhar em segurança e recuperar.** Quando a base de dados não está acessível, a aplicação regista o erro
completo e devolve um 503 simples, sem detalhes internos. Com a base de dados parada, o `/health` devolveu
503; depois de `docker compose start db`, voltou a devolver `OK` sem reiniciar o Tomcat, porque o pool
descarta as ligações mortas e abre ligações novas. É a diferença entre a ordem de arranque, que o
`depends_on` consegue tratar, e a disponibilidade, que a própria aplicação tem de tratar. Parar e arrancar
o contentor da base de dados também manteve os dados, porque eles vivem no volume.

### Resolução de problemas

**Erros na primeira versão da inicialização.** O meu primeiro `01-schema.sql` só tinha `CREATE TABLE notes`,
sem colunas nem o `;` final, e eu tinha montado o `./db/init` no serviço `web` em vez do `db`. Só o
entrypoint do PostgreSQL lê essa pasta, por isso o mount pertence ao serviço da base de dados.

**Um `=` a mais no `ROOT.xml`.** Deixei um `=` solto depois de `name="jdbc/appdb"`, o que teria tornado o
XML inválido e impedido o Tomcat de carregar o pool. Os atributos escrevem-se como `nome="valor"`.

**Erros de escrita nos comandos.** Correr `wget` sem argumentos mostrou a ajuda do BusyBox, e um
`wgetdocker` mal escrito falhou com `executable file not found in $PATH`, porque o `docker compose exec`
tenta correr o nome indicado como um programa dentro do contentor.

## Etapa 6: Colocar o Nginx à frente do Tomcat como reverse proxy

O objetivo desta etapa foi tornar o Nginx o único ponto de entrada: serve ele próprio o conteúdo estático
e reencaminha os pedidos dinâmicos para o Tomcat, sem que o Tomcat deixe de saber quem é o cliente real.

Escrevi a primeira versão da configuração do Nginx (`server`, `listen`, um `location /` com `proxy_pass`)
e as linhas `proxy_set_header`. A meu pedido, o assistente de IA acrescentou o bloco `location = /` para a
página estática e a `RemoteIpValve` no `ROOT.xml`, depois de explicar como funciona cada um, e alargou o
endpoint Java `/hello` para mostrar o endereço do cliente. Também escreveu a página inicial
(`nginx/html/index.html`).

### O que fiz

1. Analisei o `/etc/nginx/conf.d/default.conf` por defeito da imagem para perceber o `server`, o `listen`,
   o `location`, o `root`, o `index` e o `error_page`.
2. Escrevi o `nginx/conf.d/default.conf` e montei-o só de leitura por cima do ficheiro por defeito, no
   serviço `web`.
3. Pus o Nginx a servir o `index.html` estático em `/` e a reencaminhar tudo o resto para `app:8080`.
4. Acrescentei os cabeçalhos de proxy habituais, para o Tomcat receber o host, o endereço do cliente e o
   protocolo originais.
5. Configurei a `RemoteIpValve` do Tomcat para confiar nesses cabeçalhos quando vêm do proxy.

A configuração final:

```nginx
server {
    listen 80;

    location = / {
        root /usr/share/nginx/html;
        try_files /index.html =404;
    }

    location / {
        proxy_pass http://app:8080;
        proxy_set_header Host $http_host;
        proxy_set_header X-Real-IP $remote_addr;
        proxy_set_header X-Forwarded-For $proxy_add_x_forwarded_for;
        proxy_set_header X-Forwarded-Proto $scheme;
    }
}
```

### O que aprendi

**A configuração do Nginx é feita de contextos encaixados.** Cada diretiva termina com `;` e só é válida
em certos blocos. O `proxy_pass` pertence a um `location`, porque o Nginx precisa de saber a que caminhos
se aplica; pô-lo diretamente no `server` impediu o Nginx de arrancar com
`[emerg] "proxy_pass" directive is not allowed here`. O `nginx -t` verifica a configuração antes de ser
usada, por isso corro-o depois de cada alteração.

**Como o Nginx associa um pedido a um ficheiro.** O `root` é juntado ao caminho do pedido, por isso
`/images/logo.png` passa a `/usr/share/nginx/html/images/logo.png`. O `index` só se aplica quando o pedido
é para uma pasta, e funciona através de um redirecionamento interno: `/` passa a `/index.html`, que volta
a ser comparado com os `location`.

**Escolher um `location`.** Uma correspondência exata (`location = /`) ganha sempre a uma correspondência
por prefixo (`location /`), seja qual for a ordem no ficheiro. Isso permite que o `/` seja servido pelo
Nginx enquanto o `/notes`, o `/health` e tudo o resto vão para o Tomcat. Dentro do `location = /` usei
`try_files /index.html =404` em vez de `index`: o redirecionamento interno do `index` produziria
`/index.html`, que corresponde ao `location /` e seria enviado para o Tomcat. O `try_files` serve o ficheiro
diretamente. As respostas mostram quem respondeu: a página estática tem um cabeçalho `Last-Modified`, que
o Nginx acrescenta quando serve um ficheiro do disco.

**O `proxy_pass` usa o DNS do Docker.** `http://app:8080` é o nome do serviço no Compose e o porto do
Tomcat dentro da rede. Há dois "8080" diferentes envolvidos: o porto do host publicado com
`ports: "8080:80"`, que leva ao porto 80 do Nginx, e o porto 8080 do próprio Tomcat dentro da rede. Só
partilham o número por coincidência. O `curl localhost:80` falhou porque não há nada publicado no porto 80
do host.

**Verificar o que está realmente exposto.** O `ss -tulpn` no host mostrou que o único porto aberto pelo
Docker era o 8080, ocupado pelo `docker-proxy`, o processo que reencaminha o tráfego do host para o
contentor. Não aparece nem o 8080 do Tomcat nem o 5432 do PostgreSQL, por isso não são acessíveis a partir
da minha rede.

**Revelação de versões.** Um pedido a `/`, antes de o Nginx o servir, devolveu a página de 404 do Tomcat
com `Apache Tomcat/11.0.30` no corpo e `Server: nginx/1.27.5` nos cabeçalhos, revelando a versão exata das
duas camadas numa única resposta. Ambas vão ser escondidas na etapa de hardening.

**Um reverse proxy esconde o cliente do backend.** O log de acesso do Tomcat e o
`request.getRemoteAddr()` mostravam o endereço do contentor do Nginx em todos os pedidos, tal como o
próprio Nginx tinha visto o gateway do Docker na etapa 1b. A solução tem duas metades:

- O Nginx acrescenta cabeçalhos que descrevem o pedido original: `Host` (o host e o porto que o browser
  pediu, em vez de `app:8080`), `X-Real-IP`, `X-Forwarded-For` (uma lista à qual cada proxy acrescenta o
  endereço de onde recebeu o pedido, através de `$proxy_add_x_forwarded_for`) e `X-Forwarded-Proto`
  (`http` ou `https`, o que vai ser importante quando o Nginx tratar do TLS).
- A `RemoteIpValve` do Tomcat substitui o endereço do cliente e o protocolo pelos valores desses
  cabeçalhos, mas só quando o pedido vem de um proxy de confiança. Por defeito, o `internalProxies` inclui
  as gamas privadas, onde está a rede Docker. Um pedido vindo de qualquer outro sítio com um
  `X-Forwarded-For` falsificado é ignorado; caso contrário, qualquer cliente podia fazer-se passar por
  qualquer endereço.

O endpoint `/hello` mostrou cada fase:

| Fase                          | IP do cliente visto pelo Tomcat | `X-Forwarded-For` |
|-------------------------------|---------------------------------|-------------------|
| Só o proxy                    | `172.18.0.2` (Nginx)            | `null`            |
| Cabeçalhos acrescentados no Nginx | `172.18.0.2` (Nginx)        | `172.18.0.1`      |
| `RemoteIpValve` acrescentada  | `172.18.0.1`                    | `172.18.0.1`      |

`172.18.0.1` é o gateway da rede Docker, porque o `docker-proxy` faz NAT ao tráfego; num servidor real,
seria o endereço público do cliente.

**Os endereços IP dos contentores não são fixos.** Depois de reiniciar, o `172.18.0.2` pertencia ao
contentor do Nginx, quando antes tinha sido o da base de dados: os contentores recebem endereços pela
ordem em que arrancam. É por isso que todas as referências na configuração usam nomes de serviços e nunca
endereços IP.

### Resolução de problemas

**Um `$` em falta.** Escrevi primeiro `proxy_set_header X-Real-IP remote_addr;`. Sem `$`, o Nginx envia o
texto literal `remote_addr`, e o `nginx -t` não se queixa porque o valor é sintaticamente válido. Só
testar o resultado revela este tipo de erro.

**O script de IPv6 não conseguiu alterar a configuração.** Com o meu ficheiro montado só de leitura, o
`10-listen-on-ipv6-by-default.sh` da imagem registou `can not modify /etc/nginx/conf.d/default.conf
(read-only file system?)`. É apenas informativo: normalmente, o script edita o ficheiro por defeito para
acrescentar um listener IPv6, e agora a configuração é inteiramente minha.

**Tabs nos ficheiros de configuração.** Algumas linhas estavam indentadas com tabs e outras com espaços, o
que fica alinhado num editor e desalinhado noutro, incluindo no GitHub. Ativar o `expandtab` no Neovim faz
a tecla Tab inserir espaços.

## Etapa 7: Hardening

A stack funciona, mas várias predefinições são cómodas e não seguras. Esta etapa aperta-as uma de cada
vez, testando cada alteração antes de passar à seguinte.

### Esconder as versões dos servidores

As etapas 4 e 6 mostraram que uma única resposta de erro revelava a versão exata dos dois servidores:
`Server: nginx/1.27.5` nos cabeçalhos e `Apache Tomcat/11.0.30` no corpo. Saber a versão exata diz a um
atacante que vulnerabilidades conhecidas deve tentar, por isso nenhuma das duas deve ficar visível.

Acrescentei o `server_tokens off;` à configuração do Nginx. A meu pedido, o assistente de IA tirou o
`server.xml` por defeito do Tomcat da imagem e acrescentou a `ErrorReportValve` e a linha `COPY` no
Dockerfile, depois de explicar onde fica a valve e porquê. Fui eu que reconstruí a stack e testei.

#### O que fiz

1. Acrescentei o `server_tokens off;` ao bloco `server` do `nginx/conf.d/default.conf`, logo a seguir ao
   `listen`.
2. Copiei a configuração original da imagem para o repositório com
   `docker run --rm tomcat:11.0-jre21-temurin cat /usr/local/tomcat/conf/server.xml > app/tomcat/server.xml`.
3. Acrescentei uma `ErrorReportValve` ao bloco `<Host>` desse ficheiro:

   ```xml
   <Valve className="org.apache.catalina.valves.ErrorReportValve"
          showReport="false"
          showServerInfo="false" />
   ```

4. No Dockerfile, copiei o ficheiro por cima do original, como primeiro passo da etapa final.
5. Reconstruí com `docker compose up -d --build` e verifiquei com
   `curl -i http://localhost:8080/naoexiste`.

#### O que aprendi

**As diretivas são herdadas.** No bloco `server`, o `server_tokens` aplica-se a todos os `location` lá
dentro: à página estática e às respostas que vêm do Tomcat através do proxy. Dentro de um só `location`,
o outro continuaria a anunciar a versão. Com a diretiva desligada, o cabeçalho passa a ser apenas
`Server: nginx`, e as páginas de erro do próprio Nginx também deixam de mostrar a versão.

**Cada camada revela a versão à sua maneira.** O Tomcat 11 já não envia o cabeçalho `Server`, por isso o
cabeçalho das respostas era todo do Nginx. A versão do Tomcat estava no corpo das suas páginas de erro,
que são geradas pela `ErrorReportValve`. O `showServerInfo="false"` tira o nome e a versão, e o
`showReport="false"` tira também a descrição do erro, ficando só o código e a respetiva mensagem.
Esconder a versão só no Nginx não chegava, porque o Nginx passa as páginas de erro do Tomcat sem as
alterar.

**O sítio de uma valve depende do seu alcance.** A `RemoteIpValve` da etapa 6 está no `ROOT.xml`, o
contexto da aplicação. A valve dos relatórios de erro configura-se no `<Host>` do `server.xml`, por isso
abrange todos os pedidos ao host, incluindo os que não correspondem a nenhuma aplicação.

**Passar a ser dono de um ficheiro de configuração copiado.** Para mudar um elemento, tive de trazer o
`server.xml` inteiro para o repositório. A partir de agora, essa cópia é minha: se uma futura imagem do
Tomcat alterar o seu `server.xml` por defeito, a minha cópia não recebe essas alterações. A tag da imagem
está fixa na `11.0`, o que reduz o risco, mas o ficheiro deve ser comparado com o da imagem quando
atualizar o Tomcat.

**Por si só, isto não é proteção a sério.** Esconder as versões só tira uma pista fácil. Um atacante pode
continuar a tentar as vulnerabilidades conhecidas às cegas, por isso a verdadeira defesa é manter as
imagens atualizadas. Mesmo assim vale a pena, porque não custa nada e torna menos eficazes os scanners
automáticos.

#### A ter em conta

**Bind mounts de um único ficheiro e os editores.** Não me aconteceu, mas é uma armadilha comum. O `default.conf` está montado sozinho, como um único
ficheiro. Alguns editores gravam escrevendo um ficheiro novo e trocando-o pelo antigo, o que lhe dá um
inode novo, enquanto o contentor continua a ver o antigo. Reiniciar o contentor com
`docker compose restart web` aplica a alteração em qualquer caso.

### Separar as redes

Até agora, os três contentores partilhavam a rede `default` do projeto, por isso todos chegavam a todos.
Um teste rápido mostrou o problema:

```
$ docker compose exec web nc -zv db 5432
db (172.18.0.4:5432) open
```

O Nginx não tem razão nenhuma para falar com a base de dados. Além disso, é o único contentor exposto ao
exterior, por isso, se alguma vez fosse comprometido, daria a um atacante um caminho direto para o
PostgreSQL.

Fui eu que escrevi a configuração das redes, com orientação sobre o desenho.

#### O que fiz

1. Declarei duas redes ao nível de topo do `docker-compose.yml`, com a `backend` interna:

   ```yaml
   networks:
     frontend:

     backend:
       internal: true
   ```

2. Liguei cada serviço apenas às redes de que precisa:

   | Serviço | `frontend` | `backend` |
   |---------|:----------:|:---------:|
   | `web`   | sim        | não       |
   | `app`   | sim        | sim       |
   | `db`    | não        | sim       |

3. Recriei a stack e testei o isolamento.

#### O que aprendi

**Escolher que serviço faz a ponte entre as redes.** A minha primeira ideia foi pôr o Nginx nas duas redes
e a aplicação e a base de dados na `backend`. Isso voltaria a pôr o Nginx na mesma rede que a base de
dados, que é exatamente o que este passo elimina. A ponte deve ser o componente que precisa mesmo dos
dois lados: o Tomcat recebe pedidos do Nginx e guarda dados no PostgreSQL, enquanto o Nginx nunca fala
com a base de dados. A camada mais exposta deve ser também a que tem menos ligações.

**Estar em duas redes não encaminha tráfego entre elas.** Um contentor não é um router, por isso o Docker
não passa tráfego da `frontend` para a `backend` através do Tomcat. Para chegar à base de dados a partir
do Nginx, seria preciso primeiro conseguir executar código dentro do contentor do Tomcat.

**As redes e os portos publicados são mecanismos separados.** Estar numa rede decide que contentores
falam entre si. Ser acessível a partir do host depende apenas do `ports:`. O Tomcat está nas duas redes,
mas não tem `ports:`, por isso continua invisível fora do Docker.

**O que faz o `internal: true`.** Uma rede interna não tem gateway, por isso os contentores que só estão
nela não chegam à internet, e nada fora do Docker lhes chega. A rede `frontend` não pode ser interna,
porque é por ela que chega o tráfego do porto 8080 publicado. Um efeito secundário é que o Tomcat, por
estar na `frontend`, continua a poder abrir ligações de saída para a internet. Bloquear isso exigiria
filtragem do tráfego de saída, o que sai do âmbito deste projeto.

**O que os testes mostraram.**

| Teste | Resultado | Significado |
|-------|-----------|-------------|
| `web`: `nc -zv db 5432` | `nc: bad address 'db'` | O Nginx nem consegue resolver o nome |
| `db`: `ping 1.1.1.1` | `Network unreachable` | A rede interna não tem caminho para fora |
| `app`: `getent hosts db` | `172.20.0.3 db` | A ponte continua a funcionar |
| `curl localhost:8080/health` | `OK` | A stack funciona de ponta a ponta |

O `nc` não falhou por timeout: o DNS do Docker só responde pelos contentores que partilham uma rede com
quem pergunta, por isso, para o Nginx, o nome `db` simplesmente deixou de existir. O `ping` falhou de
imediato porque um contentor que só está numa rede interna não tem rota por defeito, e o kernel recusa-se
a enviar o pacote.

**Declarar uma rede, por si só, não faz nada.** O Compose só cria uma rede quando algum serviço a usa, e
assim que um serviço tem a sua própria lista `networks:`, deixa de estar ligado à `default`. É por isso
que a chave teve de ser acrescentada aos três serviços ao mesmo tempo.

#### Resolução de problemas

**O Nginx terminou ao arrancar.** Depois de recriar a stack, o contentor `web` parou com
`[emerg] host not found in upstream "app"`. O output do `up` mostrou porquê: o `web` arrancou aos 0,5 s e
o `app` aos 0,8 s. O Nginx resolve os nomes do `proxy_pass` quando arranca e, como o contentor do `app`
ainda não existia, o DNS do Docker não tinha resposta. Antes funcionava apenas porque os contentores
arrancavam, por acaso, por uma ordem favorável: o Compose não garante nenhuma ordem de arranque a não ser
que lha indiquem com `depends_on`, que é a próxima parte desta etapa. Voltar a correr
`docker compose up -d` arrancou o Nginx, porque o Tomcat já estava a correr.

**Uma rede órfã.** O `docker network ls` continuava a mostrar a `3tier-web-infra_default` depois do
`docker compose down`. O `down` só remove as redes descritas no ficheiro atual e a `default` já lá não
estava, por isso o Compose deixou-a para trás. Não tinha contentores ligados, por isso removi-a com
`docker network rm`. Se tivesse corrido o `down` antes de alterar o ficheiro, ela teria sido removida.

### Healthchecks e ordem de arranque

O passo das redes tinha acabado de mostrar o problema: o Nginx terminou ao arrancar com
`host not found in upstream "app"`, porque arrancou antes do Tomcat. O Compose não garante nenhuma ordem
de arranque a não ser que lha indiquem e, mesmo assim, "arrancado" não é o mesmo que "pronto".

Escrevi o healthcheck da base de dados e a dependência do `web` em relação ao `app`. A meu pedido, o
assistente de IA escreveu o healthcheck e a dependência do `app`, depois de explicar cada opção, e fui eu
que apliquei e testei as alterações.

#### O que fiz

1. Acrescentei ao `db` um healthcheck com o `pg_isready`:

   ```yaml
   healthcheck:
     test: ["CMD-SHELL", "pg_isready -U postgres -d ${POSTGRES_DB}"]
     interval: 5s
     timeout: 3s
     retries: 5
   ```

2. Acrescentei ao `app` um healthcheck que chama o próprio endpoint `/health` da aplicação, e pus o
   `app` a esperar que a base de dados esteja saudável:

   ```yaml
   healthcheck:
     test: ["CMD-SHELL", "curl -fs http://localhost:8080/health"]
     interval: 5s
     timeout: 3s
     retries: 5
     start_period: 20s

   depends_on:
     db:
       condition: service_healthy
   ```

3. Pus o `web` a esperar que o `app` esteja saudável, com a mesma forma do `depends_on`.
4. Recriei a stack do zero com `docker compose down` e `docker compose up -d`.

#### O que aprendi

**Um healthcheck é só um código de saída.** O Docker corre periodicamente o comando do `test` dentro do
contentor. O código 0 significa saudável e qualquer outro conta como falha, a mesma convenção do `$?` na
shell. Depois de `retries` falhas seguidas, o contentor fica marcado como `unhealthy`. O comando corre
dentro do contentor, por isso só pode usar as ferramentas lá instaladas. Verifiquei primeiro: a imagem do
PostgreSQL tem o `pg_isready`, a do Tomcat (baseada em Ubuntu) tem o `curl` e a do Nginx tem o `wget` do
BusyBox.

**O `curl` tem sucesso com páginas de erro, a não ser que lhe digam o contrário.** Por defeito, o `curl`
termina com 0 sempre que recebe uma resposta, mesmo um 503, por isso o Docker consideraria o Tomcat
saudável com a base de dados em baixo. O `-f` (`--fail`) fá-lo terminar com erro para códigos HTTP de 400
para cima. Testado dentro do contentor com uma página inexistente: código 0 sem o `-f` e 22 com ele.

**O que "saudável" significa em cada camada.** Na base de dados, o `pg_isready` verifica se o servidor
aceita ligações. No Tomcat, o `/health` só devolve 200 se uma ligação do pool for válida, por isso um
`app` saudável quer dizer que o Tomcat está a correr e consegue chegar ao PostgreSQL. É uma definição mais
útil do que "o processo está a correr".

**O `start_period` é um período de tolerância.** As falhas nos primeiros 20 segundos não contam para as
`retries`, o que dá tempo à JVM e ao Tomcat para arrancarem. Se o teste passar antes, o contentor fica
logo saudável, sem esperar o período todo.

**As formas curta e longa do `depends_on`.** A forma curta (`depends_on: [db]`) só espera que o outro
contentor arranque. O PostgreSQL precisa de alguns segundos depois de arrancar para aceitar ligações (a
inicialização em duas fases da etapa 2), por isso não chegaria. A forma longa, com
`condition: service_healthy`, espera que o healthcheck passe.

**As dependências encadeiam-se.** O `web` só depende do `app`, não do `db`. O Tomcat não consegue ficar
saudável enquanto a base de dados não estiver pronta, por isso esperar pelo `app` já implica esperar pelo
`db`. Pôr também o `db` no `web` não acrescentava nada e daria a entender que o Nginx fala com a base de
dados, logo depois de ter separado as redes para que não consiga.

As horas de arranque dos contentores mostram a cadeia a funcionar:

```
db   12:46:03
app  12:46:09   (esperou que o db ficasse saudável)
web  12:46:14   (esperou que o app ficasse saudável)
```

**O modelo do Compose continua a ser declarativo.** Quando acrescentei o healthcheck ao `db` e corri
`docker compose up -d`, só o `db` foi recriado. O `web` e o `app` ficaram `Running` porque a definição
deles não tinha mudado, e o Tomcat aguentou a recriação da base de dados porque o pool de ligações
substituiu as ligações mortas.

**O `depends_on` só conta no arranque.** Decide a ordem pela qual os contentores são criados. Não faz nada
se a base de dados falhar mais tarde: isso é tratado pela própria aplicação (etapa 5) e, para contentores
que terminam, por uma política de restart, que é a próxima parte desta etapa.

#### Resolução de problemas

**Um contentor que "desapareceu".** Depois de acrescentar o healthcheck ao `app`, mas ainda sem a
dependência no `web`, o `docker compose ps` só mostrava o `db` e o `app`. Sem `-a`, esconde os contentores
parados, e o `docker compose ps -a` mostrou o `web` com `Exited (1)`, pela mesma razão de ordem de arranque.

### Política de restart

Por defeito, um contentor que termina fica parado, como aconteceu com o contentor `web` em `Exited (1)`
até eu o arrancar à mão. Uma política de restart diz ao daemon do Docker o que fazer quando o processo
principal de um contentor termina.

Depois de perceber as opções, pedi ao assistente de IA para acrescentar a linha aos três serviços, e fui
eu que apliquei e testei.

#### O que fiz

1. Acrescentei `restart: unless-stopped` ao `db`, ao `web` e ao `app`, logo a seguir ao `image:` ou ao
   `build:`.
2. Fiz o Nginx terminar por dentro com `docker compose exec web nginx -s stop` e verifiquei que o
   contentor voltou sozinho, com o `RestartCount` a 1.
3. Parei-o com `docker compose stop web` e verifiquei que, desta vez, ficou parado.

#### O que aprendi

**As quatro políticas.**

| Política | Reinicia o contentor |
|----------|----------------------|
| `"no"` | nunca (é o defeito) |
| `on-failure` | só quando termina com um código diferente de zero |
| `always` | sempre que termina, e quando o daemon arranca |
| `unless-stopped` | como o `always`, exceto depois de ter sido parado à mão |

A diferença entre o `always` e o `unless-stopped` só se nota depois de reiniciar a máquina: um contentor
que parei de propósito fica parado com o `unless-stopped`, mas volta com o `always`. É por isso que o
`unless-stopped` é a escolha habitual.

**Quem reinicia os contentores é o daemon, não o Compose.** Quando a máquina arranca, o `dockerd` (que
ficou a arrancar com o sistema na etapa 1a) volta a levantar os contentores sozinho, sem ninguém correr
`docker compose up`, e nesse caso o `depends_on` não é aplicado. O Nginx pode arrancar antes do Tomcat,
falhar e ser reiniciado até o Tomcat estar pronto, por isso a política de restart cobre também o problema
da ordem de arranque nessa situação.

**O Docker não reinicia contentores `unhealthy`.** A política só reage quando o processo principal
termina. Um Tomcat pendurado mas vivo fica marcado como `unhealthy` e continua a correr. Substituir
contentores doentes é trabalho de um orquestrador, como o Kubernetes ou o Docker Swarm.

**Intervalo crescente entre tentativas.** Se um contentor continuar a falhar, o Docker espera cada vez
mais entre cada restart, duplicando o intervalo, para que um ciclo de falhas não sobrecarregue a máquina.

**Um arranque manual reinicia o contador.** Depois do `docker compose start web`, o `docker inspect`
mostrou o `RestartCount` de novo a 0, por isso o contador só reflete os restarts feitos pela política
desde o último arranque manual.

### Correr o Tomcat sem root

A imagem oficial do Tomcat não define utilizador (o `docker image inspect` mostra `User=""`), por isso o
Tomcat estava a correr como root:

```
$ docker compose exec app id
uid=0(root) gid=0(root) groups=0(root)
```

A meu pedido, o assistente de IA fez as alterações passo a passo, explicando cada uma e mostrando-ma
antes de eu reconstruir e testar a imagem.

#### O que fiz

1. Criei um utilizador de sistema na etapa final do Dockerfile e mudei para ele no fim:

   ```dockerfile
   RUN useradd --system --no-create-home --shell /usr/sbin/nologin tomcat
   ...
   USER tomcat
   ```

2. Reconstruí a imagem e vi a instalação da aplicação falhar (ver Resolução de problemas).
3. Mudei o `<Host>` no `server.xml` para `unpackWARs="false" autoDeploy="false"`, para o Tomcat correr a
   aplicação diretamente a partir do `.war` e nunca precisar de escrever no `webapps/`.
4. Reconstruí outra vez e verifiquei o utilizador, as permissões e a aplicação.

#### O que aprendi

**Porque é que o root num contentor importa.** Sem user namespaces, o UID 0 dentro do contentor é o mesmo
UID 0 do host. Uma vulnerabilidade na aplicação daria a um atacante execução de código como root dentro do
contentor e, se conseguisse escapar do contentor (um bug no kernel ou um mount descuidado), root no host.
Dentro do contentor, o root pode também alterar tudo: a configuração, o driver e a própria aplicação. O
Tomcat não precisa de nada disso e escuta no 8080, por isso também não precisa de root para abrir um porto
privilegiado, ao contrário do processo master do Nginx no porto 80.

**O utilizador de um serviço.** O `--system` cria uma conta com UID baixo e sem expiração de password, o
tipo de conta usado para serviços e não para pessoas. O `--no-create-home` dispensa a pasta pessoal, e o
`--shell /usr/sbin/nologin` recusa qualquer sessão com essa conta. O `RUN` fica perto do topo da etapa
final, porque nunca muda e fica em cache.

**O `USER` só afeta o que vem depois dele.** Os passos `COPY` anteriores continuam a correr como root, por
isso os ficheiros que criam ficam do root e só de leitura para o Tomcat. O processo que o contentor corre
(`catalina.sh run`) arranca como `tomcat`.

**Onde o Tomcat precisa mesmo de escrever.** A imagem já tinha preparado o `logs/`, o `temp/` e o `work/`
com permissões `1777` (graváveis por todos, com sticky bit, como o `/tmp`) para correr com outro
utilizador. O `conf/`, o `lib/`, o `bin/` e o `webapps/` pertencem ao root e devem continuar assim.

**Não descompactar o `.war` é a correção com menos privilégios.** A alternativa era dar ao `tomcat`
permissão de escrita no `webapps/` com `chown`. Mas, com `autoDeploy="true"`, o Tomcat instala qualquer
`.war` que apareça nessa pasta, por isso um atacante que lá conseguisse escrever um ficheiro poria a correr
a aplicação dele. Correr a partir do `.war` compactado mantém os ficheiros da aplicação só de leitura. O
`autoDeploy="false"` faz sentido num contentor de qualquer forma: a aplicação está fixa na imagem e muda-se
construindo uma imagem nova, não copiando ficheiros para um contentor em execução.

**O que os testes mostraram.**

| Teste | Resultado |
|-------|-----------|
| `id` | `uid=999(tomcat)` |
| `ls webapps` | só o `ROOT.war`, sem a pasta `ROOT/` descompactada |
| `touch /usr/local/tomcat/conf/teste` | `Permission denied` |
| `curl localhost:8080/notes` | as notas, como antes |

#### Resolução de problemas

**O Tomcat arrancou sem a aplicação.** Depois de acrescentar só o `useradd` e o `USER`, o
`docker compose up` falhou com `dependency failed to start: container 3tier-web-infra-app-1 is unhealthy`.
A causa original no log era:

```
SEVERE ... Exception fixing docBase for context []
java.io.IOException: Unable to create the directory [/usr/local/tomcat/webapps/ROOT]
```

Por defeito, o Tomcat descompacta o `ROOT.war` para `webapps/ROOT/`, e o utilizador `tomcat` não consegue
criar pastas numa pasta que pertence ao root. O interessante é que o log terminava na mesma com
`Server startup in [1030] milliseconds`: o processo estava vivo, mas a aplicação não existia, por isso o
`/health` devolvia 404. O healthcheck apanhou o problema porque testa a aplicação e não o processo: o
`curl -f` falhou, o contentor ficou `unhealthy` e o Compose recusou-se a continuar.

### Um utilizador da base de dados com privilégios mínimos

O Tomcat ligava-se ao PostgreSQL como `postgres`, um superutilizador. Através de qualquer falha na
aplicação, como uma SQL injection, um atacante herdaria tudo o que esse utilizador pode fazer: ler ou
apagar qualquer tabela, criar utilizadores e até correr comandos do sistema operativo no contentor da base
de dados com `COPY ... PROGRAM`.

A meu pedido, o assistente de IA fez as alterações passo a passo e mostrou-me cada uma para eu rever.
Testou primeiro o script de inicialização num contentor PostgreSQL descartável. Fui eu que escolhi a
password, recriei a base de dados e corri os testes.

#### O que fiz

1. Listei o que a aplicação precisa realmente:

   | A aplicação | Permissão |
   |-------------|-----------|
   | liga-se à `dbapp` | `CONNECT` na base de dados |
   | vê as tabelas do `public` | `USAGE` no schema |
   | lista as notas (`GET /notes`) | `SELECT` na `notes` |
   | acrescenta notas (`POST /notes`) | `INSERT` na `notes` |
   | obtém o próximo `id` (`SERIAL`) | `USAGE` na sequência `notes_id_seq` |

   Mais nada: nem `UPDATE`, nem `DELETE`, nem criar ou apagar tabelas. A tabela continua a pertencer ao
   `postgres`.

2. Acrescentei a `APP_DB_USER` e a `APP_DB_PASSWORD` ao `.env` e ao `.env.example`, com uma password
   diferente da do superutilizador, para que a fuga de uma não exponha a outra.
3. Escrevi o `db/init/02-app-user.sh`, que cria o utilizador e lhe dá exatamente essas permissões. Corre
   depois do `01-schema.sql` porque o entrypoint corre os scripts por ordem alfabética, por isso a tabela
   já existe.
4. Passei as variáveis novas ao `db` (para o script) e apontei o `DB_USER` e o `DB_PASSWORD` do `app` para
   elas. O `ROOT.xml` e o código Java não mudaram, porque já usavam `${DB_USER}` e `${DB_PASSWORD}`.
5. Recriei a base de dados com `docker compose down -v`, para os scripts de inicialização voltarem a
   correr.

#### O que aprendi

**Porquê um script de shell e não SQL.** Um ficheiro `.sql` não consegue ler variáveis de ambiente, e a
password não pode ficar escrita no repositório. O entrypoint também corre os ficheiros `.sh` de
`/docker-entrypoint-initdb.d`: executa-os se forem executáveis e faz `source` dos outros. Tornei o script
executável, para correr num processo próprio; o Git guarda essa permissão.

**Passar valores ao `psql` em segurança.** O SQL é enviado através de um heredoc, `<<'EOSQL'`. As aspas
impedem a shell de substituir o que quer que seja lá dentro. Os valores entram como variáveis do `psql`
(`-v app_user=...`): o `:"app_user"` é inserido como identificador entre aspas e o `:'app_password'` como
texto entre plicas, com escaping, por isso uma password com uma plica não parte o comando nem permite
injetar SQL. O script foi testado de propósito com a password `it's-a-test`.

**Falhar cedo.** O `set -eu` para o script no primeiro comando que falhe ou numa variável que não exista,
em vez de continuar com um valor vazio. O `-v ON_ERROR_STOP=1` faz o mesmo dentro do `psql`, que por
defeito continua depois de um comando falhar. No Compose, todas as variáveis novas usam
`${...:?mensagem}`, por isso um valor em falta impede a stack de arrancar, em vez de criar um utilizador
com a password vazia.

**A aplicação deixou de conhecer a password do superutilizador.** Antes, quem controlasse o contentor do
Tomcat podia lê-la com `env`. Agora só tem as credenciais de um utilizador que consegue ler e acrescentar
notas.

**Mudar a password mais tarde.** Tal como a `POSTGRES_PASSWORD`, a `APP_DB_PASSWORD` só é aplicada quando
o volume está vazio. Mudá-la depois no `.env` partiria a ligação, porque o utilizador na base de dados
ficaria com a antiga. Tem de ser mudada nos dois sítios: `ALTER ROLE appuser PASSWORD '...'` no `psql` e
depois `docker compose up -d app`, para o Compose recriar o contentor com o valor novo. No `.env`, o `$`
começa uma variável mesmo lá dentro, e o `#` depois de um espaço começa um comentário, por isso é melhor
evitar os dois nas passwords, a não ser que o valor esteja entre plicas.

**O que os testes mostraram.**

| Teste | Resultado |
|-------|-----------|
| `\du` | `appuser` sem atributos, ao lado do superutilizador `postgres` |
| `pg_stat_activity` | o pool ligado como `appuser`, a partir do endereço do contentor `app` |
| `POST /notes` | `Note added` (201): o `INSERT` e a sequência funcionam |
| `SELECT * FROM notes` como `appuser` | funciona |
| `DELETE FROM notes` | `permission denied for table notes` |
| `UPDATE notes ...` | `permission denied for table notes` |
| `DROP TABLE notes` | `must be owner of table notes` |
| `CREATE TABLE teste ...` | `permission denied for schema public` |

O último resultado vem de uma mudança no PostgreSQL 15: por defeito, os utilizadores comuns deixaram de
poder criar objetos no schema `public`.

## Etapa 8: Integração contínua com GitHub Actions

Até agora testava cada alteração à mão: arrancar a stack, chamar os endpoints, ver os logs. Isso depende
de me lembrar de o fazer, corre numa máquina que já tem imagens, caches e um ficheiro `.env`, e ninguém
que visite o repositório consegue ver que foi feito. A integração contínua resolve os três problemas: a
cada push, uma máquina limpa constrói o projeto e corre os testes sempre da mesma forma, e o resultado é
público.

Não tinha experiência com CI, por isso o assistente de IA começou por explicar os conceitos e como
funciona o GitHub Actions. A meu pedido, escreveu depois o script de testes e o workflow e mostrou-mos para
eu rever. Fui eu que fiz o push e acompanhei a execução no separador Actions, que passou à primeira.

### O que fiz

1. Acrescentei o `tests/smoke.sh`, um script que testa a stack em execução e termina com 1 se algum teste
   falhar.
2. Acrescentei o workflow `.github/workflows/ci.yml`:

   ```yaml
   on:
     push:
       branches: [main]
     pull_request:
       branches: [main]

   permissions:
     contents: read

   jobs:
     smoke-test:
       runs-on: ubuntu-latest
       timeout-minutes: 15
       steps:
         - uses: actions/checkout@v7
         - run: cp .env.example .env
         - run: docker compose config --quiet
         - run: docker compose up -d --build --wait --wait-timeout 180
         - run: docker compose ps -a
         - run: ./tests/smoke.sh
         - if: failure()
           run: docker compose logs
         - if: always()
           run: docker compose down -v
   ```

3. Fiz push, verifiquei que a execução ficou verde e acrescentei o badge de estado aos dois READMEs.

### O que aprendi

**O vocabulário do GitHub Actions.**

| Conceito | Significado | Aqui |
|----------|-------------|------|
| Workflow | um ficheiro YAML em `.github/workflows/`; qualquer ficheiro YAML lá é reconhecido | `ci.yml` |
| Evento | o que faz o workflow arrancar (`on:`) | um push ou pull request para o `main` |
| Runner | a máquina onde corre, uma VM nova em cada execução, destruída no fim | `ubuntu-latest`, que já traz Docker e Compose |
| Job | um conjunto de steps que correm no mesmo runner | `smoke-test` |
| Step | um comando (`run:`) ou uma action pronta (`uses:`) | checkout, `.env`, `up`, testes, `down` |
| Action | um step reutilizável escrito por outros, como uma biblioteca | `actions/checkout`, que copia o repositório para a VM vazia |

**Mais uma vez, é o código de saída que decide.** Um step que termina com um código diferente de zero faz
o job falhar, a mesma regra dos healthchecks. Sem `if:`, um step só corre se todos os anteriores tiverem
passado, por isso um `up` que falhe salta os testes. O `if: failure()` só corre depois de uma falha, e é
aí que se mostram os logs dos contentores; o `if: always()` corre em qualquer caso.

**O CI não tem `.env`.** O verdadeiro nunca sai da minha máquina, e com o `${...:?}` no ficheiro do Compose
a stack recusa-se a arrancar sem ele. Copiar o `.env.example` chega numa máquina descartável, e transforma
o CI também numa verificação do ficheiro de exemplo: uma variável acrescentada ao Compose mas esquecida no
`.env.example` parte o build.

**O `--wait` usa os healthchecks da etapa 7.** O `docker compose up --wait` só termina quando os serviços
estão saudáveis e falha se algum ficar `unhealthy`, por isso os testes nunca começam contra uma stack que
ainda está a arrancar.

**O menor privilégio também se aplica ao CI.** Por defeito, o workflow recebe um token com várias
permissões sobre o repositório. O `permissions: contents: read` limita-o a ler o código, que é tudo o que
precisa. O `timeout-minutes: 15` para uma execução pendurada muito antes do limite por defeito de 6 horas.

**Testar o hardening, e não só as funcionalidades.** O script tem dois grupos de testes. Os funcionais
verificam a página inicial, o `/health` e acrescentar e listar uma nota. Os de hardening verificam que as
versões dos servidores continuam escondidas, que o Nginx não chega à base de dados, que o Tomcat não corre
como root e que o utilizador da aplicação na base de dados não consegue apagar dados. Se uma alteração
futura desfizer sem querer parte da etapa 7, o CI fica vermelho.

**Os testes negativos precisam de um par positivo.** Um teste que prova que algo é impossível pode passar
pelo motivo errado: "o Nginx não chega à base de dados" também passaria se o contentor do Nginx estivesse
parado. Por isso, cada teste negativo tem um positivo ao lado ("o Nginx chega ao Tomcat", "o utilizador da
aplicação consegue ler as notas"), e o teste do `DELETE` verifica que o erro é `permission denied` e não
uma falha de login. Correr o script contra um porto errado confirmou que falha e termina com 1.

**O mesmo script corre localmente e no CI.** O workflow só diz quando e onde; os testes estão no script,
por isso o `./tests/smoke.sh` no meu terminal mostra exatamente o que o CI vai ver.

**Cada execução começa do zero.** Como o runner é destruído no fim de cada execução, cada build volta a
descarregar as imagens e as dependências do Maven. O GitHub Actions tem uma cache guardada fora da VM que
poderia manter as dependências do Maven e as camadas do Docker entre execuções. Deixei-a de fora de
propósito: complica o workflow, uns minutos por execução são aceitáveis aqui, e um build do zero prova que
o projeto funciona numa máquina sem nada.

## Etapa 9: Monitorização com Prometheus e Grafana

Até agora sabia que a stack funcionava porque a testava à mão, e o CI dizia-me que funcionava num dado
momento. A monitorização responde a outra pergunta: como se comportam os serviços ao longo do tempo, por
exemplo quantos pedidos o Nginx está a tratar ou quantas ligações tem a base de dados abertas. Esta etapa
acrescenta o Prometheus, para recolher os números, e o Grafana, para os mostrar, uma peça de cada vez e
testando cada uma antes da seguinte.

Fui eu que escrevi os serviços do Compose e os ficheiros de configuração. O assistente de IA explicou-me
os conceitos, deu-me a estrutura de cada ficheiro, procurou as versões atuais das imagens, validou os meus
ficheiros e encontrou um erro de indentação num deles.

### O desenho

```
nginx (stub_status) <── nginx-exporter ──┐
                                         ├── prometheus <── grafana
db (utilizador pg_monitor) <── postgres-exporter ┘
```

O Prometheus vive numa rede própria, a `monitoring`, e em mais nenhuma. Cada exporter vai ligar-se à rede
do serviço que observa e à `monitoring`, para o Prometheus ler o exporter sem nunca chegar diretamente à
base de dados nem ao Nginx. Isto mantém o isolamento da etapa 7: o Prometheus vê os exporters, não os
serviços que estão por trás deles.

Todas as imagens estão fixas nas versões que eram as atuais quando construí isto, depois de as procurar no
Docker Hub em vez de usar `latest`: `prom/prometheus:v3.17.0` e `grafana/grafana:13.3.3`.

### Prometheus

#### O que fiz

1. Declarei uma rede `monitoring` e um volume `prometheusdata` no `docker-compose.yml`.
2. Escrevi o `monitoring/prometheus.yml`:

   ```yaml
   global:
     scrape_interval: 15s

   scrape_configs:
     - job_name: prometheus
       static_configs:
         - targets: ["localhost:9090"]
   ```

3. Acrescentei um serviço `prometheus` que monta esse ficheiro só de leitura em
   `/etc/prometheus/prometheus.yml`, guarda os dados no volume `prometheusdata` em `/prometheus`, liga-se
   só à `monitoring` e publica o porto como `127.0.0.1:9090:9090`.
4. Arranquei-o e verifiquei em **Status, Target health**, em `http://localhost:9090`, que o alvo estava
   `UP`, e consultei a métrica `up`, que devolveu `1`.

#### O que aprendi

**O vocabulário.** Uma métrica é um número com nome que muda ao longo do tempo, como o
`nginx_connections_active`. Um serviço pode publicar as suas métricas em texto simples num caminho como o
`/metrics`. Um alvo (*target*) é um endereço de onde o Prometheus as recolhe, e de 15 em 15 segundos ele faz
um `GET` a cada um (um *scrape*) e guarda os valores, com a hora, na sua própria base de dados de séries
temporais. É o modelo *pull*: o Prometheus vai buscar os dados e os serviços não precisam de saber que ele
existe. Um *job* é um grupo de alvos com o mesmo papel. Um exporter é um programa pequeno que traduz um
serviço que não fala este formato, como o Nginx ou o PostgreSQL, para um que fala.

**`localhost` quer dizer "este contentor".** Dentro do contentor do Prometheus, o `localhost:9090` é o
próprio Prometheus, e é por isso que ele se consegue monitorizar com esse endereço e que não chegaria a
nada que esteja na minha máquina. Para chegar a outro contentor, o alvo usa o nome do serviço, tal como o
Nginx chega ao `app:8080`, e só funciona se os dois contentores partilharem uma rede.

**Um bind mount para a configuração, um volume para os dados.** O ficheiro de configuração vive no
repositório e é montado só de leitura, como o `default.conf` do Nginx. Os dados recolhidos mudam durante a
execução e têm de sobreviver ao contentor, por isso ficam num volume com nome. Por defeito, o Prometheus
guarda 15 dias de dados.

**Publicar em `127.0.0.1`.** O `"127.0.0.1:9090:9090"` publica o porto apenas na interface de loopback da
máquina, por isso consigo abrir a interface no meu browser mas ninguém na rede consegue. Sem o prefixo
`127.0.0.1:`, o Docker publica em todas as interfaces. O Prometheus não tem autenticação por defeito, o que
é mais uma razão para não o expor. A imagem também corre com o utilizador sem privilégios `nobody` (UID
65534).

**Validar uma configuração antes de a usar.** O `promtool`, que vem na imagem do Prometheus, verifica um
ficheiro sem arrancar o servidor:

```
docker run --rm --entrypoint promtool -v "$PWD/monitoring/prometheus.yml:/p.yml:ro" \
  prom/prometheus:v3.17.0 check config /p.yml
```

**O Prometheus lê a configuração no arranque.** Depois de editar o `prometheus.yml`, o contentor precisa de
um `docker compose restart prometheus`. Como o ficheiro está montado sozinho, alguns editores substituem-no
por um ficheiro novo que o contentor só vê quando reinicia.

#### Resolução de problemas

**Um erro de indentação no `prometheus.yml`.** Escrevi o `static_configs:` com três espaços em vez de
quatro, por isso não ficou alinhado com o `job_name`. O `promtool` indicou
`parsing YAML file: yaml: line 5: did not find expected '-' indicator`, e o contentor arrancava e parava
logo a seguir. Num item de lista em YAML, as chaves que vêm depois do `- job_name` têm de ficar alinhadas
com o `job_name`, e não com o traço.

### Grafana

#### O que fiz

1. Acrescentei uma variável ao `.env` e ao `.env.example`: a password do administrador do Grafana
   (`GRAFANA_ADMIN_PASSWORD`, um valor aleatório no `.env` e um exemplo no `.env.example`). Chamei-lhe
   primeiro `GF_PASSWORD` e depois mudei o nome, porque o Grafana trata as variáveis que começam por `GF_`
   como configuração, o que tornava o nome confuso.
2. Escrevi o `monitoring/grafana/datasources.yml`:

   ```yaml
   apiVersion: 1

   datasources:
     - name: Prometheus
       type: prometheus
       access: proxy
       url: http://prometheus:9090
       isDefault: true
   ```

3. Acrescentei um serviço `grafana` que monta esse ficheiro só de leitura em
   `/etc/grafana/provisioning/datasources/`, guarda os dados num volume `grafanadata` em `/var/lib/grafana`,
   liga-se só à `monitoring`, publica `127.0.0.1:3000:3000` e espera pelo Prometheus. O ambiente define a
   password do administrador a partir do `.env`, com a mesma verificação `${...:?}` dos outros segredos, e
   desativa o auto-registo com o `GF_USERS_ALLOW_SIGN_UP`.
4. Abri `http://localhost:3000`, entrei como `admin`, encontrei a fonte de dados do Prometheus já lá e
   carreguei em **Save & test**, que respondeu `Successfully queried the Prometheus API`.

#### O que aprendi

**O Grafana não guarda métricas.** É só a interface: liga-se a uma fonte de dados, faz-lhe perguntas numa
linguagem de consulta (PromQL) e desenha as respostas.

**O provisioning mantém a configuração no Git.** O Grafana lê os ficheiros de
`/etc/grafana/provisioning/` quando arranca e cria a fonte de dados a partir deles, por isso ninguém tem de
clicar na interface, e quem clonar o repositório fica com um Grafana a funcionar. É a mesma ideia dos
scripts do `db/init`.

**Quem consulta o Prometheus.** Com o `access: proxy`, é o contentor do Grafana que faz as consultas, e não
o meu browser. É por isso que o URL é `http://prometheus:9090`, com o nome do serviço, e não `localhost`,
que dentro do contentor do Grafana seria o próprio Grafana.

**O ficheiro de exemplo importa para o CI.** O CI cria o `.env` a partir do `.env.example`, e uma variável
que o Compose exige com `:?` e que falte no ficheiro de exemplo impediria a stack de arrancar. Acrescentar
a variável aos dois ficheiros ao mesmo tempo evita isso.

**Verificações.** Uma chamada autenticada com uma password errada devolve `401`, o endpoint de saúde
(`/api/health`) indica a base de dados como `ok`, e o contentor corre com o utilizador sem privilégios
`472`.

### Métricas do Nginx

O primeiro exporter a sério. O Nginx não publica métricas no formato do Prometheus, mas tem um módulo
pequeno incluído, o `stub_status`, que mostra contadores básicos. Um exporter lê essa página e traduz-a.

```
web (stub_status em :8081) <── nginx-exporter (:9113) <── prometheus
```

Escrevi o segundo bloco `server`, o serviço do exporter e o novo job do Prometheus. O assistente de IA
explicou o desenho, reviu os meus ficheiros e encontrou dois erros que nenhum dos comandos de validação
aponta (ver Resolução de problemas).

#### O que fiz

1. Acrescentei um segundo bloco `server` ao `nginx/conf.d/default.conf`:

   ```nginx
   server {
       listen 8081;

       location = /stub_status {
           stub_status;
       }
   }
   ```

2. Verifiquei a separação com dois pedidos: o `curl localhost:8080/stub_status` devolve um 404 do Tomcat,
   enquanto a página responde, por dentro do contentor, no porto 8081.
3. Acrescentei um serviço `nginx-exporter` (`nginx/nginx-prometheus-exporter:1.5.4`) que lê essa página,
   liga-se às redes `frontend` e `monitoring`, não tem `ports:` e espera pelo `web`:

   ```yaml
   command: --nginx.scrape-uri=http://web:8081/stub_status
   ```

4. Acrescentei um job ao `monitoring/prometheus.yml`, com o alvo `nginx-exporter:9113`.
5. Recriei a stack, reiniciei o Prometheus e verifiquei o **Target health** e as métricas.

#### O que aprendi

**Um bloco `server` à parte mantém a página privada.** O Nginx escolhe o `server` pelo porto em que o
pedido chega. Um `location /stub_status` dentro do servidor público ficaria acessível no porto 8080 a
qualquer pessoa, expondo os contadores do servidor. Num bloco próprio, no porto 8081, que não está no
`ports:` do Compose, só é acessível a partir de dentro da rede Docker. O exporter é um cliente do Nginx: o
serviço `web` não mudou de imagem nem de configuração para além desse bloco.

**O exporter fica entre duas redes.** Liga-se à `frontend` para ler o Nginx e à `monitoring` para ser lido
pelo Prometheus. O Prometheus só está na `monitoring`, por isso não chega ao Nginx nem à base de dados: do
contentor dele, o `web` e o `db` nem sequer se resolvem (`bad address`). O exporter não tem `ports:`, por
isso também não é acessível a partir do host, e corre com o utilizador sem privilégios 1001.

**De onde vem o porto do exporter.** A imagem não declara nenhum porto exposto. O valor por defeito,
`--web.listen-address=:9113`, aparece na própria ajuda do programa e no log de arranque
(`Listening on address=[::]:9113`). A fonte fiável é a ajuda ou o log da versão exata em uso, e não a
memória.

**O que o `stub_status` indica.** As ligações ativas, os totais de ligações e pedidos aceites e tratados, e
quantas ligações estão a ler, a escrever ou à espera. O exporter publica-os como
`nginx_connections_active`, `nginx_http_requests_total` e outros, mais o `nginx_up`, que vale 1 quando o
exporter consegue ler a página. Depois de alguns pedidos, o `nginx_http_requests_total` subiu a par deles.

**Os nomes dos jobs descrevem o que se mede.** O nome do job é acrescentado a todas as métricas e aparece
nas consultas e nos dashboards, por isso deve dizer o que se mede (`nginx`) e não o tipo de programa
(`exporter`), até porque vem aí um segundo exporter.

#### Resolução de problemas

**`Connection refused` em `localhost:8081`.** O `wget` dentro do contentor falhou, apesar de o Nginx estar à
escuta. O `localhost` resolve primeiro para `::1` (IPv6), e o `listen 8081;` só escuta em IPv4. Com
`127.0.0.1` funcionou. Não afeta o exporter, que se liga a `web:8081`, um nome que resolve para o endereço
IPv4 do contentor. Um serviço que só escuta em IPv4 recusa as ligações feitas a `::1`.

**Dois erros que passaram na validação.** O `--nginx.scrape-uri` do exporter não tinha o caminho, por isso
pediria o `/` no porto 8081, que dá 404, e indicaria `nginx_up 0`. O alvo do Prometheus não tinha porto, e
sem ele o Prometheus usa o 80 e não o 9113. O `docker compose config` e o `promtool` verificam a sintaxe e
não se os endereços fazem sentido, por isso a única verificação real é a página **Target health** e uma
consulta como `nginx_up`.

### Métricas do PostgreSQL

O segundo exporter segue o mesmo padrão do do Nginx, com um problema novo: tem de entrar na base de dados,
por isso precisa de credenciais, e elas não podem acabar no repositório.

```
db (role com pg_monitor) <── postgres-exporter (:9187) <── prometheus
      rede backend            backend + monitoring          monitoring
```

Fui eu que encontrei as opções de ligação do exporter no `--help` e escrevi o serviço do Compose. O
assistente de IA testou primeiro a abordagem numa base de dados descartável, escreveu o script de
inicialização `db/init/03-exporter-user.sh` (uma pequena variação do script da etapa 7) e apontou que o
meu serviço não tinha o `command` nem a lista `secrets`.

#### O que fiz

1. Acrescentei a `EXPORTER_DB_USER` e a `EXPORTER_DB_PASSWORD` ao `.env` e ao `.env.example`, e passei-as ao
   serviço `db`.
2. Criei a role em `db/init/03-exporter-user.sh`:

   ```sql
   CREATE ROLE :"exporter_user" LOGIN PASSWORD :'exporter_password';
   GRANT pg_monitor TO :"exporter_user";
   ```

3. Declarei dois secrets do Compose cujos valores vêm dessas variáveis:

   ```yaml
   secrets:
     exporter_password:
       environment: EXPORTER_DB_PASSWORD
     exporter_user:
       environment: EXPORTER_DB_USER
   ```

4. Acrescentei o serviço `postgres-exporter` nas redes `backend` e `monitoring`, sem `ports:`, que espera
   que a base de dados esteja saudável e recebe os secrets:

   ```yaml
   command:
     - --datasource.uri=db:5432/${POSTGRES_DB}?sslmode=disable
     - --datasource.user-file=/run/secrets/exporter_user
     - --datasource.pass-file=/run/secrets/exporter_password
   ```

5. Acrescentei um job `postgres` ao `monitoring/prometheus.yml`, com o alvo `postgres-exporter:9187`.
6. Recriei a base de dados com `docker compose down -v`, para o novo script de inicialização correr, e
   verifiquei os alvos e as métricas.

#### O que aprendi

**O `pg_monitor` mostra como a base de dados se comporta, e não o que ela guarda.** É uma role predefinida
que só consegue ler as vistas de estatísticas (ligações, transações, tamanhos) e mais nada. Numa base de
dados descartável, a role do exporter conseguiu ler o `pg_stat_database` mas recebeu
`permission denied for table notes`. Com o `postgres` e o `appuser`, é a terceira role, cada uma com apenas
o que precisa.

**Este exporter lê as credenciais de ficheiros.** As opções são `--datasource.uri`,
`--datasource.user-file` e `--datasource.pass-file`. Uma password passada como variável de ambiente com
`-e` fica visível no `docker inspect`, e uma escrita no ficheiro do Compose iria para o Git.

**Os secrets do Compose transformam uma variável num ficheiro.** Um secret declarado com
`environment: NOME` vai buscar o valor a uma variável, que o Compose lê do `.env`, e cria o ficheiro
`/run/secrets/<nome>` dentro dos contentores que o listam. Verifiquei num projeto de teste que funciona
com valores do `.env`, e o ficheiro é legível por todos (`-r--r--r--`), por isso o exporter, que corre como
`nobody`, consegue lê-lo. A password só existe no `.env` e nesse ficheiro, e não no ficheiro do Compose nem
no ambiente do contentor. Declarar um secret no topo não chega: cada serviço tem de listar os secrets que
recebe, senão os ficheiros não existem no contentor dele.

**Aqui é preciso o `sslmode=disable`.** A imagem do PostgreSQL tem o TLS desligado e o exporter pede-o por
defeito. Sem ele, o log do exporter diz `pq: SSL is not enabled on the server` e o `pg_up` fica a 0. Com o
`?sslmode=disable`, as métricas aparecem. É aceitável porque a ligação fica dentro da rede interna
`backend`.

**Uma base de dados, três utilizadores.** Consultar o `pg_stat_activity` mostrou uma ligação de cada um: do
`appuser` (o pool do Tomcat), da role do exporter e do `postgres` (o meu próprio `psql`). A métrica
`pg_stat_database_numbackends` indica 3, e o isolamento da etapa 7 mantém-se: o Prometheus não resolve o
`db`, e o porto 9187 não está publicado.

**O porto do exporter.** A imagem declara o `9187/tcp` como porto exposto, por isso aparece no
`docker image inspect`, e o log de arranque confirma-o (`Listening on address=[::]:9187`).

#### Resolução de problemas

**Um serviço incompleto.** A primeira versão do serviço tinha a imagem, as redes e o `depends_on`, mas não
tinha o `command` nem a lista `secrets:`. O `docker compose config` aceitou-o, porque a sintaxe é válida,
mas o exporter não saberia onde estava a base de dados nem como entrar. Tal como no exporter do Nginx, a
verificação que conta é o estado do alvo no Prometheus e uma consulta como `pg_up`.

**Um aviso inofensivo.** No arranque, o exporter regista `Error loading config ... postgres_exporter.yml`.
Procura um ficheiro de configuração opcional que não existe, e corre com os valores por defeito.

### Um dashboard como ficheiro

Com os dados a chegar ao Prometheus, o Grafana tinha uma fonte de dados e nada para ver. Um dashboard feito
a clicar na interface ficaria no volume do próprio Grafana e desapareceria com ele, por isso fiz o
provisioning a partir do repositório, da mesma forma que a fonte de dados.

O assistente de IA escreveu o JSON do dashboard, que é longo e verboso e não era o que me propus aprender.
Fui eu que acrescentei os mounts ao ficheiro do Compose.

#### O que fiz

1. Usei um ficheiro de dashboard, `monitoring/grafana/dashboards/stack-overview.json`, com nove painéis: uma
   linha de estado (Prometheus, Nginx e PostgreSQL como `UP` ou `DOWN`, o tamanho da base de dados e as
   suas ligações), os pedidos por segundo e as ligações do Nginx, e as ligações abertas e as transações por
   segundo do PostgreSQL.
2. Acrescentei um ficheiro de provider, `monitoring/grafana/dashboards.yml`, que diz ao Grafana para ler os
   dashboards de `/etc/grafana/dashboards`.
3. Montei os dois no serviço `grafana`, só de leitura:

   ```yaml
   - ./monitoring/grafana/dashboards.yml:/etc/grafana/provisioning/dashboards/dashboards.yml:ro
   - ./monitoring/grafana/dashboards:/etc/grafana/dashboards:ro
   ```

4. Recriei o Grafana e abri o dashboard em `http://localhost:3000`.

#### O que aprendi

**Dois ficheiros, dois trabalhos.** O ficheiro de provider diz ao Grafana onde procurar, e fica na pasta
`provisioning/dashboards/`, que o Grafana lê ao arrancar. Os dashboards em si são ficheiros JSON simples
na pasta para onde ele aponta. Acrescentar outro dashboard mais tarde é só juntar outro `.json`.

**Um ficheiro vai para um ficheiro, e uma pasta vai para uma pasta.** A minha primeira versão montou o
ficheiro de provider no caminho da pasta dos dashboards, e usou um nome sem `./` à frente, que o Compose
lê como um volume e não como uma pasta do repositório. O Compose aceitou-o, porque a sintaxe é válida.
Dois mounts para o mesmo destino ficam só com o último, por isso uma das minhas linhas desapareceu sem
aviso. O comando que mostra o que o Compose percebeu é o `docker compose config`, e não o `--quiet`.

**O dashboard vem do repositório e não da interface.** O provider tem `allowUiUpdates: false` e o
dashboard está marcado como não editável, por isso uma alteração feita à mão na interface não sobrevive a
um reinício. A versão que está no Git é a que conta, e quem clonar o repositório fica com o mesmo
dashboard. O Grafana não precisa de saber o identificador da fonte de dados, porque os painéis usam a
fonte por defeito, que é a que foi criada a partir do `datasources.yml`.

**Testar um dashboard sem browser.** Antes de montar o que quer que fosse no meu Grafana, o assistente
arrancou um contentor Grafana descartável com os mesmos ficheiros, verificou que ele encontrava o
dashboard e enviou todas as consultas dos painéis pela API do Grafana: as 13 devolveram dados. A mesma
verificação na minha stack mostra `finished to provision dashboards` no log do Grafana.

**Taxas e não totais.** Os contadores do Nginx e do PostgreSQL só aumentam, por isso o gráfico de um total é
uma linha a subir que diz pouco. O `rate(metrica[1m])` transforma-o num valor por segundo, em média do
último minuto, que é o que usam os painéis dos pedidos e das transações.

**O que dizem os painéis de estado.** O `nginx_up` e o `pg_up` indicam se o exporter consegue chegar ao
serviço dele, o que é mais útil do que o `up`, que só indica se o Prometheus chega ao exporter.

### Testar a monitorização

O pipeline de CI já arranca a stack inteira, incluindo o Prometheus e o Grafana, por isso a monitorização
deve ser testada lá também, da mesma forma que o hardening da etapa 7. O assistente de IA escreveu os testes
novos no `tests/smoke.sh`, num grupo "Monitoring" de dez, e eu verifiquei que passam na minha stack.

| Teste | O que protege |
|-------|---------------|
| todos os alvos do Prometheus estão ativos | os três jobs (Prometheus, Nginx, PostgreSQL) estão a ser recolhidos |
| as métricas do Nginx e do PostgreSQL são recolhidas | o `nginx_up` e o `pg_up` valem 1, e existem séries reais |
| o Grafana tem o dashboard | o dashboard do provisioning foi encontrado pelo Grafana |
| o Prometheus e o Grafana só estão publicados em localhost | os portos continuam fechados à rede |
| os exporters não estão publicados | só são acessíveis através da rede Docker |
| o Prometheus não chega diretamente ao Nginx nem à base de dados | o isolamento das redes sobrevive aos serviços novos |
| o utilizador do exporter lê estatísticas mas não a `notes` | o `pg_monitor` continua limitado às estatísticas |

**Tentar de novo em vez de esperar.** O `docker compose up --wait` só espera por serviços que tenham
healthcheck, e o Prometheus e os exporters não têm. Logo a seguir ao arranque, o Prometheus pode ter feito a
recolha do exporter do PostgreSQL antes de ele estar pronto, e só voltaria a tentar 15 segundos depois. Os
testes que dependem de dados recolhidos tentam por isso de 3 em 3 segundos durante até um minuto, e só
falham se a condição nunca se verificar. As verificações de um facto fixo, como os portos publicados, correm
uma vez.

**Cada teste negativo verifica o motivo.** "O Prometheus não chega à base de dados" só passa se o erro for
`bad address`, um nome que não se resolve, e não uma falha qualquer. O teste do `permission denied` do
exporter é igual: prova que a role é restrita e não que o login falhou.

**Verificar portos sem ler JSON.** O `docker compose port <serviço> <porto>` mostra o endereço publicado, como
`127.0.0.1:9090`, ou `:0` quando nada está publicado, por isso um único `grep` ao endereço verifica tanto
a ligação ao loopback como a ausência de um porto publicado.

**A password não aparece.** O teste do Grafana lê a password do administrador do `.env` e entrega-a ao
`curl` através da configuração dele no standard input, por isso nunca aparece na lista de processos nem no
log do CI.

**Custo.** Com mais quatro imagens a descarregar, a execução do CI demorou 1 minuto e 12 segundos, muito
abaixo do limite de 15 minutos do job.

## Etapa 10: Proteger a aplicação à entrada

O Nginx é a única entrada, por isso é o sítio certo para travar os abusos mais comuns antes de chegarem ao
Tomcat. Esta etapa acrescenta ao `nginx/conf.d/default.conf` um limite de pedidos por segundo, um limite do
tamanho dos pedidos e cabeçalhos de segurança.

Decidi logo no início que esta etapa não alteraria a firewall da máquina onde estou a trabalhar (ver
abaixo). O assistente de IA escreveu a configuração a meu pedido e testou-a num Nginx descartável, com um
backend falso, antes de eu a aplicar, e fui eu que reiniciei o verdadeiro e o testei.

#### O que fiz

1. Acrescentei um limite de pedidos: uma zona partilhada no topo do ficheiro, aplicada ao `location` que
   faz proxy:

   ```nginx
   limit_req_zone $binary_remote_addr zone=per_ip:10m rate=10r/s;
   ...
   limit_req zone=per_ip burst=20 nodelay;
   limit_req_status 429;
   ```

2. Acrescentei um limite ao corpo dos pedidos: `client_max_body_size 8k;`. As notas têm no máximo 100
   caracteres.
3. Acrescentei três cabeçalhos de segurança no bloco `server`:

   ```nginx
   add_header X-Content-Type-Options "nosniff" always;
   add_header X-Frame-Options "DENY" always;
   add_header Referrer-Policy "no-referrer" always;
   ```

4. Reiniciei o Nginx, verifiquei os cabeçalhos e enviei 60 pedidos seguidos para ver o limite a funcionar.
5. Acrescentei três testes ao `tests/smoke.sh`, num grupo "Edge protection".

#### O que aprendi

**Como funciona o limite.** O `limit_req_zone` cria uma tabela em memória com um contador por endereço de
cliente (`$binary_remote_addr`), com 10 MB, que permite 10 pedidos por segundo. É uma diretiva do contexto
`http`, e é por isso que fica no topo do `default.conf`, fora do bloco `server`: o Nginx inclui o ficheiro
dentro do `http`. O `limit_req` aplica a zona a um `location`. A ideia é um balde que se enche a 10 pedidos
por segundo: o `burst=20` deixa o cliente usar até 20 pedidos extra de uma vez, para um browser que abre
várias coisas ao mesmo tempo não ser castigado, e o `nodelay` serve-os logo, sem os pôr em fila.

**429 e não 503.** Por defeito, o Nginx rejeita os pedidos a mais com 503, que parece uma falha do servidor.
O `limit_req_status 429` devolve "Too Many Requests", que diz o que aconteceu. O teste de 60 pedidos deu 23
respostas `200` e depois quase só `429`, com um `200` de vez em quando, conforme o balde se ia enchendo.

**O que fica limitado.** O limite está no `location` que faz proxy para o Tomcat. A página inicial estática
é um ficheiro e custa pouco a servir, e está num `location` à parte, por isso 40 pedidos seguidos deram
todos 200.

**Aqui, todos partilham o mesmo endereço.** O Nginx vê a gateway da rede Docker, `172.18.0.1`, como cliente
(etapa 6), por isso nesta máquina todos os clientes partilham um único contador. Num servidor real é
preciso verificar que endereço o Nginx realmente vê, porque o limite é por endereço.

**413 para corpos grandes.** O `client_max_body_size` faz o Nginx rejeitar um corpo maior antes de chegar à
aplicação. Um pedido de 20 KB recebeu `413 Request Entity Too Large`, e um pequeno passou.

**O que fazem os três cabeçalhos.** O `nosniff` impede o browser de adivinhar o tipo de um ficheiro, o
`X-Frame-Options: DENY` impede que a página seja mostrada dentro de uma frame de outro sítio
(*clickjacking*), e o `Referrer-Policy: no-referrer` impede o browser de dizer a outros sítios de que página
veio o visitante. O `always` junta-os também às respostas de erro: a resposta `413` também os levou.

**A herança do `add_header`.** Um `location` herda os `add_header` do `server` só se não tiver nenhum
próprio. Se um `location` acrescentasse um cabeçalho, perdia estes três. Nenhum dos meus o faz, por isso
todas as respostas, estáticas e vindas do proxy, os têm.

**Fica de fora de propósito: o Content-Security-Policy.** É o mais forte destes cabeçalhos, mas a minha
página inicial tem o CSS e o JavaScript escritos dentro do HTML, e uma política que os permitisse
precisaria do `'unsafe-inline'`, que lhe tira quase todo o valor. Usá-lo a sério obrigaria a mover esse
código para ficheiros à parte, e só o `/` é servido pelo Nginx a partir do disco, por isso isso também
mudaria o encaminhamento.

**O que não se vê no Grafana.** Disse que o dashboard podia mostrar as respostas 429, e estava errado. O
`stub_status` só conta ligações e pedidos no total, sem o código da resposta. Vê-las exigiria analisar o log
de acesso do Nginx, o que fica fora deste projeto. Aparecem no `docker compose logs web` e no resultado do
`curl`.

**Testes que mudam o que vem a seguir.** O teste da rajada esvazia o balde do limite, por isso corre em
último e espera três segundos, o suficiente para o balde voltar a encher, antes de terminar. Correr o
script duas vezes seguidas passou nas duas.

#### A firewall do host: uma decisão

Considerei acrescentar regras de firewall à máquina onde estou a trabalhar, usando a cadeia `DOCKER-USER`, e
decidi que não. As razões foram que as regras alterariam o kernel da minha própria distribuição WSL2, que um
erro podia cortar a rede do Docker, e que no WSL2 em modo `nat` é o Windows, e não as regras Linux, que
decide o que a rede local consegue alcançar. Pertencem à máquina onde o projeto vai mesmo correr, por isso o
que está no repositório é só orientação, em [DEPLOYMENT.pt.md](DEPLOYMENT.pt.md), marcada expressamente
como não testada aqui.
