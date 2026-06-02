import os
from PIL import Image

def fix_logo():
    path = r"d:\gold_expense_app\assets\logo\logo.png"
    img = Image.open(path)
    if img.mode != 'RGBA':
        img = img.convert('RGBA')

    # Get bounding box of non-transparent pixels
    bbox = img.getbbox()
    if not bbox:
        print("Image is entirely transparent!")
        return
    
    # Crop to exact pixels of the logo
    cropped = img.crop(bbox)
    cw, ch = cropped.size
    
    # Create for splash screen: Android 12 requires it to fit inside a circle
    # The circle diameter is roughly 2/3 of the square side.
    # We want max(cw, ch) to be about 0.5 of the square side to ensure it fits safely inside the circle.
    splash_size = int(max(cw, ch) * 2.5) # Scale to give plenty of padding
    
    # Launcher foreground: can be slightly larger, maybe 0.6 of square side
    launcher_size = int(max(cw, ch) * 1.8)
    
    def create_padded(cropped_img, size, output_name):
        canvas = Image.new('RGBA', (size, size), (0, 0, 0, 0))
        # paste cropped image into center of canvas
        offset = ((size - cw) // 2, (size - ch) // 2)
        canvas.paste(cropped_img, offset)
        # downscale to a reasonable size to avoid massive files (flutter_launcher_icons recommends 1024x1024 max really, but 1152x1152 is ideal for splash)
        canvas.thumbnail((1152, 1152), Image.Resampling.LANCZOS)
        out_path = os.path.join(r"d:\gold_expense_app\assets\logo", output_name)
        canvas.save(out_path, "PNG")
        print(f"Saved {output_name} (size: {canvas.size})")

    create_padded(cropped, splash_size, "splash_logo.png")
    create_padded(cropped, launcher_size, "launcher_foreground.png")

fix_logo()
