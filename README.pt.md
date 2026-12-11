# Infraestrutura Web em 3 Camadas: Nginx, Tomcat e PostgreSQL

[![CI](https://github.com/cib3rx121/3tier-web-infra/actions/workflows/ci.yml/badge.svg)](https://github.com/cib3rx121/3tier-web-infra/actions/workflows/ci.yml)

[English](README.md) | **Português**

Uma infraestrutura de três camadas para uma aplicação web em Java, em contentores Docker.

Construí este projeto passo a passo para aprender os fundamentos de infraestrutura na prática:
contentores, redes, reverse proxy, servidores aplicacionais e bases de dados, bem como as práticas que os
mantêm seguros e fiáveis. Cada etapa, incluindo os problemas que encontrei e como os resolvi, está
documentada em [docs/NOTES.pt.md](docs/NOTES.pt.md).

## Arquitetura

```mermaid
flowchart LR
    user([Browser]) -->|"HTTP, único porto publicado"| proxy
    proxy["Camada 1: Nginx<br/>reverse proxy"]
    app["Camada 2: Tomcat<br/>aplicação web Java"]
    db[("Camada 3: PostgreSQL<br/>volume persistente")]
    proxy -->|"rede frontend"| app
    app -->|"rede backend (interna)"| db
```

| Camada       | Tecnologia | Função                                                 |
|--------------|------------|--------------------------------------------------------|
| Apresentação | Nginx      | Reverse proxy, conteúdo estático, cabeçalhos de segurança |
| Aplicação    | Tomcat     | Corre a aplicação web Java (`.war`)                    |
| Dados        | PostgreSQL | Armazenamento persistente                              |

## Princípios de desenho

- Um contentor por camada, para que cada uma possa ser atualizada, escalada e isolada de forma independente.
- Só o reverse proxy está exposto ao host. A aplicação e a base de dados só são acessíveis através das
  redes internas do Docker.
- A aplicação Java é compilada durante o build da imagem Docker (multi-stage), por isso o Docker é o
  único pré-requisito.
- Cada componente tem só os privilégios de que precisa: o Tomcat corre com um utilizador sem privilégios
  e com os ficheiros da aplicação só de leitura, e a aplicação liga-se à base de dados com um utilizador
  que só pode ler e acrescentar notas.
- Os healthchecks controlam a ordem de arranque, mas a aplicação também deve recuperar sozinha se a
  base de dados falhar mais tarde.

## Progresso

- [x] Instalar o Docker Engine (CLI) no WSL2 / Ubuntu
- [x] Correr o Nginx manualmente com `docker run`
- [x] Correr o PostgreSQL num contentor com um volume persistente
- [x] Descrever os serviços com Docker Compose
- [x] Empacotar a aplicação Java e corrê-la no Tomcat
- [x] Ligar a aplicação ao PostgreSQL
- [x] Colocar o Nginx à frente do Tomcat como reverse proxy
- [x] Hardening: versões dos servidores escondidas, redes frontend e backend separadas, healthchecks e
  ordem de arranque, política de restart, Tomcat sem root, utilizador da base de dados com privilégios mínimos
- [x] Pipeline de CI com testes automáticos

## Requisitos

Docker Engine com o plugin Compose. Testado em Ubuntu 26.04 no WSL2.

## Como correr

As três camadas estão ligadas entre si. O Nginx é o único ponto de entrada: serve ele próprio a página
inicial estática em `/` e reencaminha todos os outros pedidos para o Tomcat, que lê e escreve notas no
PostgreSQL através de um pool de ligações. O schema da base de dados é criado automaticamente no
primeiro arranque.

As credenciais não estão guardadas no repositório. Copia o ficheiro de exemplo e define as tuas passwords,
uma para o superutilizador do PostgreSQL e outra para o utilizador da aplicação na base de dados:

```
cp .env.example .env
```

O `.env` está no `.gitignore`, por isso nunca entra num commit. O Compose recusa-se a arrancar se
alguma das variáveis não estiver definida.

Depois arranca a stack e experimenta através do Nginx:

```
docker compose up -d --build
docker compose ps

curl http://localhost:8080/
curl http://localhost:8080/health
curl http://localhost:8080/notes
curl --data "text=A minha nota" http://localhost:8080/notes
```

| Endpoint  | Método | Servido por | Descrição                                                      |
|-----------|--------|-------------|----------------------------------------------------------------|
| `/`       | GET    | Nginx       | Página inicial estática                                        |
| `/health` | GET    | Tomcat      | `OK` (200) se a base de dados estiver acessível, 503 caso contrário |
| `/notes`  | GET    | Tomcat      | Lista as notas guardadas no PostgreSQL                         |
| `/notes`  | POST   | Tomcat      | Acrescenta uma nota a partir do parâmetro `text` (máximo de 100 caracteres) |
| `/hello`  | GET    | Tomcat      | Mostra o nome do contentor e o endereço do cliente visto pelo Tomcat |

Só o porto 8080 está publicado no host. O Tomcat e o PostgreSQL só são acessíveis dentro da rede Docker.

`docker compose down` para e remove os contentores, mas mantém o volume da base de dados.
`docker compose down -v` apaga também o volume e, com ele, todos os dados.

## Testes

O `tests/smoke.sh` verifica a stack em execução: que os endpoints funcionam e que o hardening continua
em vigor (versões dos servidores escondidas, isolamento das redes, Tomcat sem root e um utilizador da
base de dados que não consegue apagar dados). Com a stack a correr:

```
./tests/smoke.sh
```

O GitHub Actions corre o mesmo script a cada push e pull request para o `main`
([.github/workflows/ci.yml](.github/workflows/ci.yml)): constrói a stack completa numa máquina Ubuntu
limpa, espera que os healthchecks passem, corre os testes e mostra os logs dos contentores se alguma
coisa falhar.

## Trabalho com IA

Construí este projeto com um assistente de IA (Claude) a trabalhar ao meu lado, como trabalharia com um
colega mais experiente. Fui eu que tomei as decisões, escrevi a configuração da infraestrutura, fiz o
deploy de cada alteração e resolvi tudo o que se partiu pelo caminho. O assistente explicou-me os
conceitos quando precisei, reviu a minha configuração e orientou-me quando fiquei bloqueado. Também
acrescentou algumas linhas de configuração a meu pedido, depois de as explicar.

Algumas partes estavam fora do que me propus aprender aqui, por isso foi o assistente que as escreveu e
eu revi-as: a aplicação Java (a minha formação é em C e Assembly), o script de testes em shell, o workflow
de CI e a página inicial. Também me ajudou a escrever esta documentação a partir do que fiz e aprendi em
cada etapa.

Cada etapa em [docs/NOTES.pt.md](docs/NOTES.pt.md) indica que partes foram minhas e quais foram do
assistente.
