package com.example.app;

import jakarta.annotation.Resource;
import jakarta.servlet.annotation.WebServlet;
import jakarta.servlet.http.HttpServlet;
import jakarta.servlet.http.HttpServletRequest;
import jakarta.servlet.http.HttpServletResponse;

import javax.sql.DataSource;
import java.io.IOException;
import java.io.PrintWriter;
import java.sql.Connection;
import java.sql.PreparedStatement;
import java.sql.ResultSet;
import java.sql.SQLException;
import java.util.logging.Level;
import java.util.logging.Logger;

/**
 * Reads and writes rows in the "notes" table.
 *
 *   GET  /notes            lists all notes
 *   POST /notes text=...   adds a note
 *
 * The servlet does not know where the database is or how to log in. It asks
 * Tomcat for the connection pool registered under the name "jdbc/appdb";
 * the pool itself is configured outside the code, in Tomcat's context file.
 */
@WebServlet("/notes")
public class NotesServlet extends HttpServlet {

    private static final Logger LOG = Logger.getLogger(NotesServlet.class.getName());
    private static final int MAX_LENGTH = 100;

    /** Injected by Tomcat from the JNDI resource "jdbc/appdb". */
    @Resource(name = "jdbc/appdb")
    private DataSource dataSource;

    @Override
    protected void doGet(HttpServletRequest request, HttpServletResponse response) throws IOException {
        String sql = "SELECT id, text FROM notes ORDER BY id";

        // try-with-resources: the connection, statement and result set are closed
        // automatically at the end of the block, even if an exception is thrown.
        // Closing a pooled connection returns it to the pool instead of disconnecting.
        try (Connection connection = dataSource.getConnection();
             PreparedStatement statement = connection.prepareStatement(sql);
             ResultSet rows = statement.executeQuery()) {

            response.setContentType("text/plain;charset=UTF-8");
            PrintWriter out = response.getWriter();
            int count = 0;
            while (rows.next()) {
                out.println(rows.getLong("id") + ": " + rows.getString("text"));
                count++;
            }
            if (count == 0) {
                out.println("(no notes yet)");
            }
        } catch (SQLException e) {
            databaseError(response, e);
        }
    }

    @Override
    protected void doPost(HttpServletRequest request, HttpServletResponse response) throws IOException {
        request.setCharacterEncoding("UTF-8");
        String text = request.getParameter("text");

        if (text == null || text.isBlank() || text.length() > MAX_LENGTH) {
            response.sendError(HttpServletResponse.SC_BAD_REQUEST,
                    "Parameter 'text' is required and must be at most " + MAX_LENGTH + " characters");
            return;
        }

        // The "?" placeholder keeps user input separate from the SQL text,
        // which prevents SQL injection.
        String sql = "INSERT INTO notes (text) VALUES (?)";
        try (Connection connection = dataSource.getConnection();
             PreparedStatement statement = connection.prepareStatement(sql)) {

            statement.setString(1, text.strip());
            statement.executeUpdate();

            response.setStatus(HttpServletResponse.SC_CREATED);
            response.setContentType("text/plain;charset=UTF-8");
            response.getWriter().println("Note added");
        } catch (SQLException e) {
            databaseError(response, e);
        }
    }

    /** Logs the full error for the operator, but returns no details to the client. */
    private static void databaseError(HttpServletResponse response, SQLException e) throws IOException {
        LOG.log(Level.SEVERE, "Database error", e);
        response.sendError(HttpServletResponse.SC_SERVICE_UNAVAILABLE, "Database unavailable");
    }
}
