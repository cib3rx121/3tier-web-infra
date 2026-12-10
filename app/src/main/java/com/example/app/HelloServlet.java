package com.example.app;

import jakarta.servlet.annotation.WebServlet;
import jakarta.servlet.http.HttpServlet;
import jakarta.servlet.http.HttpServletRequest;
import jakarta.servlet.http.HttpServletResponse;

import java.io.IOException;
import java.net.InetAddress;

/**
 * Minimal servlet used to check that the application tier works.
 *
 * Tomcat creates one instance of this class and calls doGet() for every
 * GET request to /hello. The response includes the container's hostname,
 * which makes it easy to see which container answered.
 */
@WebServlet("/hello")
public class HelloServlet extends HttpServlet {

    @Override
    protected void doGet(HttpServletRequest request, HttpServletResponse response) throws IOException {
        response.setContentType("text/plain;charset=UTF-8");
        response.getWriter().println("Hello from Tomcat");
        response.getWriter().println("Container: " + InetAddress.getLocalHost().getHostName());
    }
}
