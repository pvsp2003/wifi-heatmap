package com.example.wifi_heatmap

import android.opengl.GLES11Ext
import android.opengl.GLES20
import com.google.ar.core.Coordinates2d
import com.google.ar.core.Frame
import java.nio.ByteBuffer
import java.nio.ByteOrder
import java.nio.FloatBuffer

/*
 * Small OpenGL helpers for the AR screen. You don't need to understand
 * these to use the app — they just:
 *   1. draw the live camera picture full-screen (CameraBackgroundRenderer)
 *   2. draw colored dots in 3D where samples were taken (SampleDotRenderer)
 */

private fun floatBuffer(size: Int): FloatBuffer =
    ByteBuffer.allocateDirect(size * 4).order(ByteOrder.nativeOrder()).asFloatBuffer()

private fun compileShader(type: Int, source: String): Int {
    val shader = GLES20.glCreateShader(type)
    GLES20.glShaderSource(shader, source)
    GLES20.glCompileShader(shader)
    val status = IntArray(1)
    GLES20.glGetShaderiv(shader, GLES20.GL_COMPILE_STATUS, status, 0)
    if (status[0] == 0) {
        val log = GLES20.glGetShaderInfoLog(shader)
        GLES20.glDeleteShader(shader)
        throw RuntimeException("Shader compile failed: $log")
    }
    return shader
}

private fun linkProgram(vertex: String, fragment: String): Int {
    val program = GLES20.glCreateProgram()
    GLES20.glAttachShader(program, compileShader(GLES20.GL_VERTEX_SHADER, vertex))
    GLES20.glAttachShader(program, compileShader(GLES20.GL_FRAGMENT_SHADER, fragment))
    GLES20.glLinkProgram(program)
    return program
}

/** Draws ARCore's camera image as the background. */
class CameraBackgroundRenderer {
    var textureId = -1
        private set

    private var program = 0
    private var aPosition = 0
    private var aTexCoord = 0

    // A full-screen rectangle in OpenGL coordinates (-1..1).
    private val quadCoords = floatBuffer(8).apply {
        put(floatArrayOf(-1f, -1f, +1f, -1f, -1f, +1f, +1f, +1f)); position(0)
    }
    private val quadTexCoords = floatBuffer(8)

    fun createOnGlThread() {
        val textures = IntArray(1)
        GLES20.glGenTextures(1, textures, 0)
        textureId = textures[0]
        val target = GLES11Ext.GL_TEXTURE_EXTERNAL_OES
        GLES20.glBindTexture(target, textureId)
        GLES20.glTexParameteri(target, GLES20.GL_TEXTURE_WRAP_S, GLES20.GL_CLAMP_TO_EDGE)
        GLES20.glTexParameteri(target, GLES20.GL_TEXTURE_WRAP_T, GLES20.GL_CLAMP_TO_EDGE)
        GLES20.glTexParameteri(target, GLES20.GL_TEXTURE_MIN_FILTER, GLES20.GL_LINEAR)
        GLES20.glTexParameteri(target, GLES20.GL_TEXTURE_MAG_FILTER, GLES20.GL_LINEAR)

        program = linkProgram(
            """
            attribute vec4 a_Position;
            attribute vec2 a_TexCoord;
            varying vec2 v_TexCoord;
            void main() { gl_Position = a_Position; v_TexCoord = a_TexCoord; }
            """.trimIndent(),
            """
            #extension GL_OES_EGL_image_external : require
            precision mediump float;
            varying vec2 v_TexCoord;
            uniform samplerExternalOES u_Texture;
            void main() { gl_FragColor = texture2D(u_Texture, v_TexCoord); }
            """.trimIndent()
        )
        aPosition = GLES20.glGetAttribLocation(program, "a_Position")
        aTexCoord = GLES20.glGetAttribLocation(program, "a_TexCoord")
    }

    fun draw(frame: Frame) {
        // When the screen rotates/resizes, ask ARCore how to map the camera
        // image onto our rectangle.
        if (frame.hasDisplayGeometryChanged()) {
            quadCoords.position(0)
            quadTexCoords.position(0)
            frame.transformCoordinates2d(
                Coordinates2d.OPENGL_NORMALIZED_DEVICE_COORDINATES, quadCoords,
                Coordinates2d.TEXTURE_NORMALIZED, quadTexCoords
            )
        }
        if (frame.timestamp == 0L) return // camera not ready yet

        quadCoords.position(0)
        quadTexCoords.position(0)
        GLES20.glDisable(GLES20.GL_DEPTH_TEST)
        GLES20.glDepthMask(false)
        GLES20.glUseProgram(program)
        GLES20.glActiveTexture(GLES20.GL_TEXTURE0)
        GLES20.glBindTexture(GLES11Ext.GL_TEXTURE_EXTERNAL_OES, textureId)
        GLES20.glVertexAttribPointer(aPosition, 2, GLES20.GL_FLOAT, false, 0, quadCoords)
        GLES20.glVertexAttribPointer(aTexCoord, 2, GLES20.GL_FLOAT, false, 0, quadTexCoords)
        GLES20.glEnableVertexAttribArray(aPosition)
        GLES20.glEnableVertexAttribArray(aTexCoord)
        GLES20.glDrawArrays(GLES20.GL_TRIANGLE_STRIP, 0, 4)
        GLES20.glDisableVertexAttribArray(aPosition)
        GLES20.glDisableVertexAttribArray(aTexCoord)
        GLES20.glDepthMask(true)
    }
}

/** Draws round, soft-edged colored dots at 3D positions. */
class SampleDotRenderer {
    private var program = 0
    private var aPosition = 0
    private var aColor = 0
    private var uMvp = 0
    private var uSize = 0

    fun createOnGlThread() {
        program = linkProgram(
            """
            uniform mat4 u_Mvp;
            uniform float u_Size;
            attribute vec4 a_Position;
            attribute vec3 a_Color;
            varying vec3 v_Color;
            void main() {
                gl_Position = u_Mvp * a_Position;
                gl_PointSize = u_Size / gl_Position.w; // smaller when far away
                v_Color = a_Color;
            }
            """.trimIndent(),
            """
            precision mediump float;
            varying vec3 v_Color;
            void main() {
                vec2 c = gl_PointCoord - 0.5;
                float d = dot(c, c);
                if (d > 0.25) discard;                       // make it round
                float alpha = 1.0 - smoothstep(0.12, 0.25, d); // soft edge
                gl_FragColor = vec4(v_Color, 0.9 * alpha);
            }
            """.trimIndent()
        )
        aPosition = GLES20.glGetAttribLocation(program, "a_Position")
        aColor = GLES20.glGetAttribLocation(program, "a_Color")
        uMvp = GLES20.glGetUniformLocation(program, "u_Mvp")
        uSize = GLES20.glGetUniformLocation(program, "u_Size")
    }

    /** [data] holds x, y, z, r, g, b for each dot. */
    fun draw(viewProjection: FloatArray, data: FloatArray, count: Int) {
        if (count == 0) return
        val buffer = floatBuffer(count * 6).apply { put(data, 0, count * 6) }

        GLES20.glUseProgram(program)
        GLES20.glEnable(GLES20.GL_BLEND)
        GLES20.glBlendFunc(GLES20.GL_SRC_ALPHA, GLES20.GL_ONE_MINUS_SRC_ALPHA)
        GLES20.glUniformMatrix4fv(uMvp, 1, false, viewProjection, 0)
        GLES20.glUniform1f(uSize, 140f)

        val stride = 6 * 4
        buffer.position(0)
        GLES20.glVertexAttribPointer(aPosition, 3, GLES20.GL_FLOAT, false, stride, buffer)
        buffer.position(3)
        GLES20.glVertexAttribPointer(aColor, 3, GLES20.GL_FLOAT, false, stride, buffer)
        GLES20.glEnableVertexAttribArray(aPosition)
        GLES20.glEnableVertexAttribArray(aColor)
        GLES20.glDrawArrays(GLES20.GL_POINTS, 0, count)
        GLES20.glDisableVertexAttribArray(aPosition)
        GLES20.glDisableVertexAttribArray(aColor)
        GLES20.glDisable(GLES20.GL_BLEND)
    }
}
