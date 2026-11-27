// ImgConv.java - converts the ASCII PPM (P3) images written by the Verilog
// testbenches into PNG files, optionally scaling them up.
//
// USAGE
//   java ImgConv in.ppm out.png [scale]
//   java ImgConv <dir>                 converts every *.ppm in dir to *.png
//   java ImgConv cmp a.ppm b.png       prints the number of differing pixels
//                                      (b may be PPM or PNG), exit 1 if any

import java.awt.image.BufferedImage;
import java.io.*;
import java.nio.file.*;
import java.util.*;
import javax.imageio.ImageIO;

public class ImgConv {
    static BufferedImage read(File f) throws IOException {
        if (!f.getName().endsWith(".ppm")) return ImageIO.read(f);
        StreamTokenizer t = new StreamTokenizer(new BufferedReader(new FileReader(f), 1 << 20));
        t.resetSyntax();
        t.wordChars(33, 126);
        t.whitespaceChars(0, 32);
        t.nextToken();                                   // P3
        int w = nextInt(t), h = nextInt(t);
        nextInt(t);                                      // maxval
        BufferedImage img = new BufferedImage(w, h, BufferedImage.TYPE_INT_RGB);
        for (int y = 0; y < h; y++)
            for (int x = 0; x < w; x++) {
                int r = nextInt(t), g = nextInt(t), b = nextInt(t);
                img.setRGB(x, y, r << 16 | g << 8 | b);
            }
        return img;
    }

    static int nextInt(StreamTokenizer t) throws IOException {
        t.nextToken();
        return Integer.parseInt(t.sval);
    }

    static void convert(File in, File out, int scale) throws IOException {
        BufferedImage src = read(in);
        BufferedImage dst = new BufferedImage(src.getWidth() * scale, src.getHeight() * scale,
                                              BufferedImage.TYPE_INT_RGB);
        for (int y = 0; y < dst.getHeight(); y++)
            for (int x = 0; x < dst.getWidth(); x++)
                dst.setRGB(x, y, src.getRGB(x / scale, y / scale));
        ImageIO.write(dst, "png", out);
    }

    public static void main(String[] a) throws IOException {
        if (a[0].equals("cmp")) {
            BufferedImage p = read(new File(a[1])), q = read(new File(a[2]));
            int diff = 0;
            if (p.getWidth() != q.getWidth() || p.getHeight() != q.getHeight()) {
                System.out.println("size differs");
                System.exit(1);
            }
            for (int y = 0; y < p.getHeight(); y++)
                for (int x = 0; x < p.getWidth(); x++)
                    if ((p.getRGB(x, y) & 0xFFFFFF) != (q.getRGB(x, y) & 0xFFFFFF)) diff++;
            System.out.println(diff + " pixels differ");
            System.exit(diff == 0 ? 0 : 1);
        }
        File f = new File(a[0]);
        if (f.isDirectory()) {
            for (File p : Objects.requireNonNull(f.listFiles()))
                if (p.getName().endsWith(".ppm")) {
                    try {
                        convert(p, new File(p.getPath().replace(".ppm", ".png")), 1);
                    } catch (RuntimeException | IOException e) {
                        // a frame the simulation was still writing when it ended
                        System.out.println("skipped incomplete image " + p.getName());
                    }
                }
        } else {
            convert(f, new File(a[1]), a.length > 2 ? Integer.parseInt(a[2]) : 1);
        }
    }
}
