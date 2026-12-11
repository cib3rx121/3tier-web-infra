FROM maven:3.9-eclipse-temurin-21 AS build
WORKDIR /build
COPY pom.xml .
RUN mvn dependency:copy -Dartifact=org.postgresql:postgresql:42.7.15 -DoutputDirectory=/build/drivers
COPY src ./src
RUN mvn package

FROM tomcat:11.0-jre21-temurin
ENV CATALINA_OPTS="-Dorg.apache.tomcat.util.digester.PROPERTY_SOURCE=org.apache.tomcat.util.digester.EnvironmentPropertySource"
RUN useradd --system --no-create-home --shell /usr/sbin/nologin tomcat
COPY tomcat/server.xml /usr/local/tomcat/conf/server.xml
COPY --from=build /build/drivers/ /usr/local/tomcat/lib/
COPY tomcat/ROOT.xml /usr/local/tomcat/conf/Catalina/localhost/ROOT.xml
COPY --from=build /build/target/app.war /usr/local/tomcat/webapps/ROOT.war
USER tomcat
