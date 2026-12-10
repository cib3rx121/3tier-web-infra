FROM maven:3.9-eclipse-temurin-21 AS build
WORKDIR /build
COPY pom.xml .
COPY src ./src
RUN mvn package
FROM tomcat:11.0-jre21-temurin
COPY --from=build /build/target/app.war /usr/local/tomcat/webapps/ROOT.war
