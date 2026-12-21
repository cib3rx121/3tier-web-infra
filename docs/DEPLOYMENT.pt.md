# Correr isto num servidor

[English](DEPLOYMENT.md) | **Português**

Esta página lista o que convém ver ao passar a stack de uma máquina de desenvolvimento para um servidor
Linux a sério. **Nada disto está aplicado nem testado neste repositório.** A stack foi construída e testada
numa máquina com WSL2 e no GitHub Actions, e os pontos abaixo são orientação para a máquina onde ela vai
mesmo correr.

## Firewall do host

O Docker publica um porto acrescentando regras suas ao filtro de pacotes do kernel, e o tráfego para um
porto publicado é encaminhado diretamente para o contentor. Uma regra na cadeia `INPUT`, que é onde
ferramentas como o `ufw` costumam trabalhar, não o vê, por isso um porto pode parecer bloqueado e continuar
acessível.

- As regras que têm de valer para o tráfego dos contentores ficam na cadeia `DOCKER-USER`, que o Docker
  avalia antes das suas próprias regras e nunca reescreve.
- Parte-se de um bloqueio por defeito, e permite-se só o que tem de ser acessível: o porto web (e o 443 quando
  houver TLS) e o SSH a partir de endereços de confiança.
- A verificação faz-se a partir de outra máquina, e não do próprio servidor. As ligações a partir de
  `localhost` seguem outro caminho e não provam nada sobre o que o exterior consegue alcançar.
- As regras acrescentadas à mão perdem-se no reinício, a não ser que sejam guardadas pelo mecanismo de
  persistência da distribuição.

## TLS

A stack serve HTTP simples. Num servidor real, o Nginx deve escutar no 443 com um certificado, redirecionar
o porto 80 para ele e acrescentar o cabeçalho `Strict-Transport-Security` quando o HTTPS estiver a
funcionar. O Nginx já envia o `X-Forwarded-Proto`, mas o Tomcat ainda não o usa (não tem a `RemoteIpValve`), por
isso a aplicação precisaria dessa valve para saber qual era o esquema original.

## Endereços dos clientes e o limite de pedidos

O limite conta os pedidos por endereço de cliente. Na máquina de desenvolvimento, o Nginx vê a gateway do
Docker (`172.18.0.1`) em todos os pedidos, por isso todos partilham o mesmo contador (etapas 6 e 10 das
notas). Num servidor Linux, as ligações vindas de outras máquinas costumam manter o endereço real, mas
convém verificá-lo no log de acesso do Nginx antes de confiar no limite.

## Segredos

- Os valores do `.env.example` são exemplos, e o CI usa-os. Nunca os uses num servidor real.
- Usa passwords longas e diferentes para cada conta no `.env`, e deixa o ficheiro legível só pelo dono
  (`chmod 600 .env`).

## Acesso à monitorização

O Prometheus e o Grafana estão publicados apenas em `127.0.0.1`. Num servidor, chega-se ao Grafana por um
túnel SSH (`ssh -L 3000:localhost:3000 utilizador@servidor`) em vez de o publicar.

## Manutenção

- As tags das imagens estão fixas, por isso as atualizações são deliberadas: muda-se a tag, reconstrói-se e
  correm-se os testes.
- O `docker compose down -v` apaga a base de dados. Faz-se primeiro uma cópia dos dados, por exemplo com o
  `pg_dump`.
